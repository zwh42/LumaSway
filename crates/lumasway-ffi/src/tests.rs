use lumasway_imaging::IngestCatalog;
use super::*;

#[test]
fn grid_preview_range_borrows_only_the_supplied_prefix() {
    let jpeg = include_bytes!("../../../docs/planning/ios-prototype/rainy-street.jpg");
    let mut prefix = b"\0\0\0\x18ftypcrx ".to_vec();
    let offset = prefix.len();
    prefix.extend_from_slice(jpeg);
    prefix.extend_from_slice(&[0; 10]);
    let empty = LumaSwayJpegRange::default();
    let locate = |p: &[u8]| unsafe { lumasway_ingest_embedded_jpeg_range(p.as_ptr(), p.len()) };
    let found = locate(&prefix);
    assert_eq!(found.offset, offset);
    assert_eq!(&prefix[found.offset..found.offset + found.len], jpeg);
    assert_eq!(locate(&prefix[..offset + jpeg.len() / 2]), empty);
    assert_eq!(locate(jpeg), empty);
    assert_eq!(unsafe { lumasway_ingest_embedded_jpeg_range(ptr::null(), 50) }, empty);
    assert_eq!(unsafe { lumasway_ingest_embedded_jpeg_range(prefix.as_ptr(), usize::MAX) }, empty);
}

#[test]
fn explicit_ingest_selection_limits_discovery_before_raw_jpeg_pairing() {
    let source = tempdir().unwrap();
    let root = source.path();
    std::fs::create_dir(root.join("DCIM")).unwrap();
    for name in ["A.JPG", "A.ARW", "B.JPG", "DCIM/C.JPG", "notes.txt"] {
        std::fs::write(root.join(name), name.as_bytes()).unwrap();
    }

    let scan = |names: &[&str]| {
        let selection: Vec<_> = names.iter().map(|name| root.join(name)).collect();
        let request = CString::new(
            json!({
                "sourceDir": root,
                "options": {"metadataOnly": true},
                "selectedFiles": selection,
            })
            .to_string(),
        )
        .unwrap();
        let mut error = ptr::null_mut();
        let result = unsafe { lumasway_ingest_scan_json(request.as_ptr(), &mut error) };
        assert!(error.is_null() && !result.is_null());
        let catalog: IngestCatalog =
            serde_json::from_slice(unsafe { CStr::from_ptr(result) }.to_bytes()).unwrap();
        unsafe { lumasway_string_free(result) };
        catalog
    };

    assert!(scan(&[]).items.is_empty());
    assert!(
        scan(&["notes.txt", "DCIM/C.JPG", "missing.jpg"])
            .items
            .is_empty()
    );
    let jpeg = scan(&["A.JPG", "A.JPG"]);
    assert_eq!(jpeg.summary.total_files_found, 1);
    assert_eq!(jpeg.items.len(), 1);
    assert_eq!(Path::new(&jpeg.items[0].primary_path), root.join("A.JPG"));
    assert!(!jpeg.items[0].is_raw_jpeg_pair);
    let pair = scan(&["A.JPG", "A.ARW"]);
    assert_eq!(pair.summary.total_files_found, 2);
    assert_eq!(pair.items.len(), 1);
    assert_eq!(Path::new(&pair.items[0].primary_path), root.join("A.ARW"));
    assert_eq!(
        pair.items[0].companion_path.as_deref().map(Path::new),
        Some(root.join("A.JPG").as_path())
    );
    assert!(pair.items[0].is_raw_jpeg_pair);
}

#[test]
fn ingest_progress_tracks_paired_photos_and_selected_skips() {
    type Counts = std::sync::Mutex<Vec<(usize, usize)>>;
    unsafe extern "C" fn record(context: *mut c_void, processed: usize, total: usize) {
        let counts = unsafe { &*context.cast::<Counts>() };
        counts.lock().unwrap().push((processed, total));
    }

    let source = tempdir().unwrap();
    let destination = tempdir().unwrap();
    for name in ["A.ARW", "A.JPG", "B.JPG", "C.JPG"] {
        std::fs::write(source.path().join(name), name.as_bytes()).unwrap();
    }
    let counts = Counts::default();
    let context = ptr::from_ref(&counts).cast_mut().cast();
    let request = CString::new(
        json!({
            "sourceDir": source.path(), "options": {"metadataOnly": true},
        })
        .to_string(),
    )
    .unwrap();
    let mut error = ptr::null_mut();
    let result = unsafe {
        lumasway_ingest_scan_json_with_progress(request.as_ptr(), context, Some(record), &mut error)
    };
    assert!(error.is_null() && !result.is_null());
    let catalog: IngestCatalog =
        serde_json::from_slice(unsafe { CStr::from_ptr(result) }.to_bytes()).unwrap();
    unsafe { lumasway_string_free(result) };
    assert_eq!(*counts.lock().unwrap(), [(0, 3), (1, 3), (2, 3), (3, 3)]);

    let pair = catalog
        .items
        .iter()
        .find(|item| item.is_raw_jpeg_pair)
        .unwrap();
    let request = CString::new(
        json!({
            "destinationDir": destination.path(),
            "catalog": catalog,
            "decisions": [{"itemId": pair.id, "flag": "picked"}],
        })
        .to_string(),
    )
    .unwrap();
    for (copied, skipped) in [(2, 0), (0, 2)] {
        counts.lock().unwrap().clear();
        let result = unsafe {
            lumasway_ingest_copy_json_with_progress(
                request.as_ptr(),
                context,
                Some(record),
                &mut error,
            )
        };
        assert!(error.is_null() && !result.is_null());
        let report: lumasway_imaging::BatchCopyReport =
            serde_json::from_slice(unsafe { CStr::from_ptr(result) }.to_bytes()).unwrap();
        unsafe { lumasway_string_free(result) };
        assert_eq!(
            (report.copied_files, report.skipped_existing_files),
            (copied, skipped)
        );
        assert_eq!(*counts.lock().unwrap(), [(0, 1), (1, 1)]);
    }
}

#[test]
fn platform_renderer_preserves_the_borrowed_frames_float_pixels() {
    unsafe extern "C" fn render(context: *mut c_void, rgba: *mut f32, len: usize) -> bool {
        // Test supplies an array with exactly the length requested by the renderer.
        unsafe { ptr::copy_nonoverlapping(context.cast::<f32>(), rgba, len) };
        true
    }
    let mut values = [
        -0.5,
        1.75,
        f32::NAN,
        0.5,
        0.0,
        f32::INFINITY,
        0.125,
        1.0,
        2.5,
        -0.125,
        0.625,
        0.0,
        f32::NEG_INFINITY,
        0.375,
        -0.25,
        1.0,
        f32::from_bits(1),
        -0.0,
        f32::MAX,
        f32::NAN,
        0.5,
        0.125,
        -0.25,
        1.0,
        0.625,
        0.75,
        -1.5,
        0.0,
        4.5,
        0.0,
        f32::INFINITY,
        1.0,
        0.25,
        f32::NAN,
        -0.25,
        1.0,
        0.75,
        -0.125,
        f32::NEG_INFINITY,
        1.0,
        -0.0,
        f32::from_bits(2),
        f32::MIN,
        f32::INFINITY,
    ];
    let borrowed = LumaSwayLinearFrame {
        width: 11,
        height: 1,
        rgba: values.as_ptr(),
        len: values.len(),
        source_kind: 1,
    };
    let old = unsafe { read_platform_frame(&borrowed).unwrap() };
    let new = render_platform_frame(11, 1, 1, values.as_mut_ptr().cast(), render).unwrap();
    assert_eq!(new.pixels.len(), old.pixels.len());
    for (actual, expected) in new.pixels.into_iter().zip(old.pixels) {
        assert_eq!(actual.map(f32::to_bits), expected.map(f32::to_bits));
    }
    assert_eq!(new.decoder, old.decoder);
    assert_eq!(new.classification, old.classification);
    assert_eq!(new.scene_referred, old.scene_referred);
}

#[test]
fn platform_renderer_propagates_cancellation() {
    unsafe extern "C" fn cancel(_: *mut c_void, _: *mut f32, _: usize) -> bool {
        false
    }
    let result = render_platform_frame(1, 1, 0, ptr::null_mut(), cancel);
    assert!(matches!(result, Err(error) if error == "platform frame rendering did not complete"));
}

#[test]
fn platform_renderer_starts_with_zeroed_rgba_storage() {
    unsafe extern "C" fn render(_: *mut c_void, rgba: *mut f32, len: usize) -> bool {
        let rgba = unsafe { std::slice::from_raw_parts_mut(rgba, len) };
        if !rgba.iter().all(|value| value.to_bits() == 0) {
            return false;
        }
        rgba[..3].copy_from_slice(&[0.125, 0.25, 0.5]);
        true
    }
    let decoded = render_platform_frame(3, 1, 1, ptr::null_mut(), render).unwrap();
    assert_eq!(decoded.pixels, vec![[0.125, 0.25, 0.5], [0.0; 3], [0.0; 3]]);
}
use tempfile::tempdir;

#[test]
fn opening_verified_copies_shares_images_only_for_the_same_original() {
    let dir = tempdir().unwrap();
    let original = dir.path().join("photo.raw");
    std::fs::write(&original, b"fixture for a platform-decoded photo").unwrap();
    let decoded =
        PlatformFrameSource::from_kind(1)
            .unwrap()
            .into_image(2, 2, vec![[0.125, 0.5, 1.25]; 4]);
    let first = make_project(
        &original,
        &dir.path().join("first.photoproj"),
        true,
        decoded.clone(),
    )
    .unwrap();
    let second_path = dir.path().join("second.photoproj");
    drop(make_project(&original, &second_path, true, decoded).unwrap());
    let second_arg = CString::new(second_path.to_str().unwrap()).unwrap();
    let digest = CString::new(first.store().inspect().unwrap().original_sha256).unwrap();
    let mismatched_digest = CString::new("0".repeat(64)).unwrap();
    let mut error = ptr::null_mut();
    unsafe {
        let miss = lumasway_session_open_verified_copy(
            &first,
            mismatched_digest.as_ptr(),
            second_arg.as_ptr(),
            &mut error,
        );
        assert!(miss.is_null());
        assert!(error.is_null());
        let reopened = lumasway_session_open_verified_copy(
            &first,
            digest.as_ptr(),
            second_arg.as_ptr(),
            &mut error,
        );
        assert!(error.is_null());
        assert!(!reopened.is_null());
        let reopened = Box::from_raw(reopened);
        assert!(ptr::eq(first.original(), reopened.original()));
        assert_ne!(first.store().root(), reopened.store().root());
        assert_eq!(reopened.store().root(), second_path);
    }
}

#[test]
fn c_abi_demo_session_render_ai_and_export_roundtrip() {
    let dir = tempdir().unwrap();
    let demo = CString::new(dir.path().join("demo.png").to_str().unwrap()).unwrap();
    let proj = CString::new(dir.path().join("demo.photoproj").to_str().unwrap()).unwrap();
    let out_jpg = CString::new(dir.path().join("out.jpg").to_str().unwrap()).unwrap();
    let fmt = CString::new("jpeg").unwrap();
    let cs = CString::new("srgb").unwrap();
    let mut err: *mut c_char = ptr::null_mut();

    unsafe {
        assert!(lumasway_create_demo_photo(demo.as_ptr(), &mut err));
        let sess = lumasway_session_create(demo.as_ptr(), proj.as_ptr(), false, &mut err);
        assert!(!sess.is_null());

        let inspect = lumasway_session_inspect_json(sess, true, &mut err);
        assert!(!inspect.is_null());
        let inspect_str = CStr::from_ptr(inspect).to_str().unwrap().to_string();
        lumasway_string_free(inspect);
        assert!(inspect_str.contains("project"));
        assert!(inspect_str.contains("stats"));

        let analyzed = lumasway_session_analyze_json(sess, ptr::null(), true, &mut err);
        assert!(!analyzed.is_null());
        let analyzed_val: serde_json::Value =
            serde_json::from_str(CStr::from_ptr(analyzed).to_str().unwrap()).unwrap();
        lumasway_string_free(analyzed);
        assert_eq!(
            analyzed_val["analysis"]["tonal"]["zones"]
                .as_array()
                .unwrap()
                .len(),
            11
        );
        assert_eq!(
            analyzed_val["analysis"]["radar"].as_array().unwrap().len(),
            6
        );
        assert!(analyzed_val["scopes"]["vectorscopeB64"].is_string());

        let compared = lumasway_session_compare_reference_json(
            sess,
            ptr::null(),
            demo.as_ptr(),
            false,
            &mut err,
        );
        assert!(!compared.is_null());
        let compared_val: serde_json::Value =
            serde_json::from_str(CStr::from_ptr(compared).to_str().unwrap()).unwrap();
        lumasway_string_free(compared);
        assert_eq!(compared_val["diff"]["tonalKeyMatches"], true);

        let mut buf = LumaSwayRgbaBuffer {
            width: 0,
            height: 0,
            data: ptr::null_mut(),
            len: 0,
        };
        assert!(lumasway_session_render_rgba(
            sess,
            ptr::null(),
            600,
            &mut buf,
            &mut err
        ));
        assert_eq!(buf.width, 600);
        assert_eq!(buf.height, 400);
        assert_eq!(buf.len, 600 * 400 * 4);
        lumasway_buffer_free(buf);

        let ai_req = CString::new(
            r#"{"profile":"mock","prompt":"Keep sky detail and cool slightly","requestId":"ffi-ai-1","sendPreview":false}"#,
        )
        .unwrap();
        let ai_resp = lumasway_session_ai_plan_json(sess, ai_req.as_ptr(), &mut err);
        assert!(!ai_resp.is_null());
        let ai_val: serde_json::Value =
            serde_json::from_str(CStr::from_ptr(ai_resp).to_str().unwrap()).unwrap();
        lumasway_string_free(ai_resp);

        #[cfg(feature = "local-advisor-only")]
        for (profile, send_preview) in [("openrouter", false), ("mock", true)] {
            let request = CString::new(
                json!({
                    "profile": profile,
                    "prompt": "keep sky detail",
                    "requestId": "local-only-check",
                    "sendPreview": send_preview,
                })
                .to_string(),
            )
            .unwrap();
            assert!(lumasway_session_ai_plan_json(sess, request.as_ptr(), &mut err).is_null());
            assert!(!err.is_null());
            assert_eq!(
                CStr::from_ptr(err).to_str().unwrap(),
                "This build uses the on-device photo advisor."
            );
            lumasway_string_free(err);
            err = ptr::null_mut();
        }

        let plan_str = CString::new(serde_json::to_string(&ai_val["plan"]).unwrap()).unwrap();
        let applied =
            lumasway_session_apply_plan_json(sess, plan_str.as_ptr(), 0.75, false, &mut err);
        assert!(!applied.is_null());
        lumasway_string_free(applied);

        let exported = lumasway_session_export_json(
            sess,
            out_jpg.as_ptr(),
            fmt.as_ptr(),
            cs.as_ptr(),
            90,
            0,
            &mut err,
        );
        assert!(!exported.is_null());
        lumasway_string_free(exported);

        lumasway_session_free(sess);

        // Verify new FFI auth status & offline provider test endpoints.
        let auth_st = lumasway_auth_status_json(&mut err);
        assert!(!auth_st.is_null());
        let auth_val: serde_json::Value =
            serde_json::from_str(CStr::from_ptr(auth_st).to_str().unwrap()).unwrap();
        lumasway_string_free(auth_st);
        assert!(auth_val["statuses"].is_array());
        if cfg!(feature = "local-advisor-only") {
            assert_eq!(auth_val, json!({"authFile": "", "statuses": []}));
            let raw = lumasway_providers_json();
            assert!(!raw.is_null());
            let catalog: serde_json::Value =
                serde_json::from_slice(CStr::from_ptr(raw).to_bytes()).unwrap();
            lumasway_string_free(raw);
            assert_eq!(catalog["providers"].as_array().unwrap().len(), 1);
            assert_eq!(catalog["providers"][0]["id"], "mock");
            assert_eq!(catalog["advisories"], json!([]));
        }

        let probe_req = CString::new(r#"{"profile":"mock"}"#).unwrap();
        let probe_res = lumasway_provider_test_json(probe_req.as_ptr(), &mut err);
        if cfg!(feature = "local-advisor-only") {
            assert!(probe_res.is_null());
            assert!(!err.is_null());
            assert_eq!(
                CStr::from_ptr(err).to_str().unwrap(),
                "This build uses the on-device photo advisor."
            );
            lumasway_string_free(err);
        } else {
            assert!(!probe_res.is_null());
            let probe_val: serde_json::Value =
                serde_json::from_str(CStr::from_ptr(probe_res).to_str().unwrap()).unwrap();
            lumasway_string_free(probe_res);
            assert_eq!(probe_val["ok"], true);
            assert_eq!(probe_val["provider"], "mock");
        }
    }
}
