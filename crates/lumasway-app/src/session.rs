use crate::AppError;
use lumasway_color::TargetColorSpace;
use lumasway_contract::EditRecipe;
use lumasway_imaging::{
    DecodedImage, ImageStats, RenderOptions, RenderedImage, analyze_image,
    photo_analysis::{SCRUB_PREVIEW_MAX_EDGE, WORK_PREVIEW_MAX_EDGE, build_working_copy},
    render_cpu,
};
use lumasway_store::{ProjectInspect, ProjectStore, StoreError};
use std::{path::Path, sync::Arc};

/// A writable project paired with immutable source pixels. Only verified copies share pixels.
pub struct Session {
    store: ProjectStore,
    images: Arc<SessionImages>,
}

struct SessionImages {
    original: DecodedImage,
    work: DecodedImage,
    scrub: DecodedImage,
    stats: ImageStats,
}

fn matches_source(info: &ProjectInspect, image: &DecodedImage) -> bool {
    (info.width, info.height, info.classification, &info.decoder)
        == (
            image.width,
            image.height,
            image.classification,
            &image.decoder,
        )
}

impl Session {
    pub fn create(
        input: &Path,
        project: &Path,
        portable: bool,
        image: DecodedImage,
    ) -> Result<Self, StoreError> {
        let store = ProjectStore::create(
            project,
            input,
            portable,
            image.classification,
            image.decoder.clone(),
            image.width,
            image.height,
        )?;
        Ok(Self::from_decoded(store, image))
    }

    pub fn open(store: ProjectStore) -> Result<Self, AppError> {
        let source = store.resolve_original_path()?;
        let image = store.decode_source(&source)?;
        Ok(Self::from_decoded(store, image))
    }

    pub fn reopen_with_frame(store: ProjectStore, image: DecodedImage) -> Result<Self, AppError> {
        if !matches_source(&store.inspect()?, &image) {
            return Err(AppError::SourceMismatch);
        }
        Ok(Self::from_decoded(store, image))
    }

    fn from_decoded(store: ProjectStore, original: DecodedImage) -> Self {
        let work = build_working_copy(&original, WORK_PREVIEW_MAX_EDGE);
        let scrub = build_working_copy(&work, SCRUB_PREVIEW_MAX_EDGE);
        let stats = analyze_image(&scrub);
        Self {
            store,
            images: Arc::new(SessionImages {
                original,
                work,
                scrub,
                stats,
            }),
        }
    }

    /// The caller verifies the digest of the cached original before staging the copy.
    /// A cache miss is distinct from a failure to inspect the destination.
    pub fn verified_copy(
        &self,
        store: ProjectStore,
        original_sha256: &str,
    ) -> Result<Option<Self>, StoreError> {
        let info = store.inspect()?;
        if !info.portable
            || info.read_only
            || !info.original_available
            || info.original_sha256 != original_sha256
            || !matches_source(&info, self.original())
        {
            return Ok(None);
        }
        Ok(Some(Self {
            store,
            images: Arc::clone(&self.images),
        }))
    }

    pub fn store(&self) -> &ProjectStore {
        &self.store
    }
    pub fn publish_staged_project(&mut self, destination: &Path) -> Result<(), StoreError> {
        self.store.publish_staged_project(destination)
    }
    pub fn stats(&self) -> &ImageStats {
        &self.images.stats
    }
    pub fn original(&self) -> &DecodedImage {
        &self.images.original
    }
    pub fn working(&self) -> &DecodedImage {
        &self.images.work
    }
    pub fn scrub(&self) -> &DecodedImage {
        &self.images.scrub
    }

    /// None means the unedited original. A zero edge always uses the full source.
    pub fn render_preview(
        &self,
        recipe: Option<&EditRecipe>,
        max_edge: u32,
    ) -> Result<RenderedImage, AppError> {
        let source = match max_edge {
            0 => self.original(),
            1..=SCRUB_PREVIEW_MAX_EDGE => self.scrub(),
            _ if max_edge <= WORK_PREVIEW_MAX_EDGE => self.working(),
            _ => self.original(),
        };
        let assets = recipe.map(|r| self.store.render_assets(r)).transpose()?;
        let options = RenderOptions {
            target_color_space: TargetColorSpace::Srgb,
            max_edge: (max_edge > 0 && source.width.max(source.height) > max_edge)
                .then_some(max_edge),
        };
        let identity;
        let recipe = match recipe {
            Some(r) => r,
            None => {
                identity = EditRecipe::default();
                &identity
            }
        };
        Ok(render_cpu(source, recipe, assets.as_ref(), options)?)
    }
}
