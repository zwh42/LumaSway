//! Exercise only the safe API shared by automation and native adapters.
use lumasway_app::{AppError, Session, analyze_project, preview_plan};
use lumasway_contract::{EditOperation, EditPlan, EditRecipe, InputClassification};
use lumasway_imaging::{
    DecodedImage,
    photo_analysis::{SCRUB_PREVIEW_MAX_EDGE, WORK_PREVIEW_MAX_EDGE},
};
use lumasway_store::StoreError;
use tempfile::{TempDir, tempdir};

fn fixture() -> (TempDir, Session) {
    sized_fixture(16)
}

fn sized_fixture(height: u32) -> (TempDir, Session) {
    let dir = tempdir().unwrap();
    let input = dir.path().join("原片.raw");
    std::fs::write(&input, b"stand-in for the platform-decoded source").unwrap();
    let width = WORK_PREVIEW_MAX_EDGE + 32;
    let image = DecodedImage {
        width,
        height,
        pixels: (0..width * height)
            .map(|i| [(i % 31) as f32 / 64., 0.1, 0.25])
            .collect(),
        classification: InputClassification::LinearRaw,
        decoder: "fixture".into(),
        scene_referred: true,
        source_icc_bytes: None,
    };
    let session = Session::create(&input, &dir.path().join("test.photoproj"), true, image).unwrap();
    (dir, session)
}

#[test]
fn preview_is_read_only_and_matches_commit_at_the_same_strength() {
    let (_dir, session) = fixture();
    let store = session.store();
    let before = store.inspect().unwrap();
    let mut plan = EditPlan {
        schema_version: 1,
        asset_id: "wrong".to_owned(),
        base_revision: 0,
        request_id: "exposure".to_owned(),
        summary: None,
        intent_understanding: None,
        operations: vec![EditOperation::Set {
            id: "light.exposure".to_owned(),
            value: 1.0.into(),
            reason: None,
        }],
    };
    assert!(matches!(
        preview_plan(&before, &plan, 0.5),
        Err(StoreError::AssetMismatch { .. })
    ));
    plan.asset_id = before.asset_id.clone();
    assert!(matches!(
        preview_plan(&before, &plan, f64::NAN),
        Err(StoreError::Contract(_))
    ));
    let (recipe, changes) = preview_plan(&before, &plan, 0.5).unwrap();
    assert_eq!(recipe.light_exposure, 0.5);
    assert_eq!(store.inspect().unwrap().current_revision, 0);
    let committed = store.apply_plan(&plan, 0.5, false).unwrap();
    assert_eq!(committed.recipe, recipe);
    assert_eq!(committed.changes, changes);
    let after = store.inspect().unwrap();
    assert!(matches!(
        preview_plan(&after, &plan, 0.5),
        Err(StoreError::RevisionConflict { .. })
    ));
    assert_eq!(after.original_sha256, before.original_sha256);
}

#[test]
fn preview_pyramid_and_analysis_match_across_adapters() {
    let (_dir, session) = fixture();
    let identity = EditRecipe::default();
    for edge in [
        0,
        128,
        SCRUB_PREVIEW_MAX_EDGE,
        WORK_PREVIEW_MAX_EDGE,
        WORK_PREVIEW_MAX_EDGE + 1,
    ] {
        let original = session.render_preview(None, edge).unwrap();
        let edited = session.render_preview(Some(&identity), edge).unwrap();
        assert_eq!(
            original.width,
            if edge == 0 {
                session.original().width
            } else {
                edge
            }
        );
        assert_eq!(original.pixels, edited.pixels);
    }
    let analysis = |src| {
        analyze_project(session.store(), src, &identity, false)
            .unwrap()
            .0
    };
    assert_eq!(analysis(session.original()), analysis(session.scrub()));
}

#[test]
fn reopening_checks_decoder_even_when_dimensions_match() {
    let (_dir, session) = fixture();
    let mut other = session.original().clone();
    other.decoder = "other".into();
    assert!(matches!(
        Session::reopen_with_frame(session.store().clone(), other),
        Err(AppError::SourceMismatch)
    ));
}

#[test]
fn compare_every_catalog_look_without_commit() {
    use lumasway_app::style::{Preference, Request};
    let (_dir, session) = sized_fixture(72);
    let presets = lumasway_contract::smart_presets();
    for chunk in presets.chunks(4) {
        let ids: Vec<_> = chunk.iter().map(|p| p.id.clone()).collect();
        let order: Vec<_> = ids.iter().rev().cloned().collect();
        let result = Request {
            presets: ids.clone(),
            preference: Some(Preference {
                order: order.clone(),
                reason: "preserve light".into(),
            }),
            ..Default::default()
        }
        .run(&session)
        .unwrap();
        assert_eq!(result.fits.len(), presets.len());
        assert_eq!(result.preference.unwrap().order, order);
        assert!(result.profile.is_none() && result.outside.is_none());
        for (id, candidate) in ids.iter().zip(&result.candidates) {
            assert_eq!(id, &candidate.id);
            assert!((0.25..=1.).contains(&candidate.strength));
            assert!(candidate.after.detail.inside.is_none());
        }
    }
    assert_eq!(session.store().inspect().unwrap().current_revision, 0);
    for presets in [vec!["unknown".to_string()], vec![presets[0].id.clone(); 2]] {
        assert!(
            Request {
                presets,
                ..Default::default()
            }
            .run(&session)
            .is_err()
        );
    }
    assert!(
        Request {
            references: vec!["missing".into(); 7],
            ..Default::default()
        }
        .run(&session)
        .is_err()
    );
}
