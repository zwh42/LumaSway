//! Native frame provenance shared by the library bridge and the macOS decode helper.
//! Identifiers are persisted in project manifests. Never relabel a preview as sensor data.
use crate::DecodedImage;
use lumasway_contract::InputClassification;

pub struct PlatformFrameSource(InputClassification, &'static str);

#[cfg(target_vendor = "apple")]
const DECODERS: [&str; 3] = ["apple-imageio", "apple-raw", "apple-embedded-preview"];
#[cfg(target_os = "android")]
const DECODERS: [&str; 3] = ["android-raster", "android-raw", "android-embedded-preview"];
#[cfg(target_os = "windows")]
const DECODERS: [&str; 3] = ["windows-raster", "windows-raw", "windows-embedded-preview"];
#[cfg(not(any(target_vendor = "apple", target_os = "android", target_os = "windows")))]
const DECODERS: [&str; 3] = ["native-raster", "native-raw", "native-embedded-preview"];

impl PlatformFrameSource {
    pub fn from_kind(kind: u32) -> Result<Self, &'static str> {
        let classification = match kind {
            0 => InputClassification::Raster,
            1 => InputClassification::LinearRaw,
            2 => InputClassification::EmbeddedPreview,
            _ => return Err("unknown platform frame source kind"),
        };
        Ok(Self(classification, DECODERS[kind as usize]))
    }

    pub fn into_image(self, width: u32, height: u32, pixels: Vec<[f32; 3]>) -> DecodedImage {
        let Self(classification, decoder) = self;
        DecodedImage {
            width,
            height,
            pixels,
            classification,
            decoder: decoder.into(),
            scene_referred: classification == InputClassification::LinearRaw,
            source_icc_bytes: None,
        }
    }
}

pub(crate) fn requires_native_frame(decoder: &str) -> bool {
    ["apple-", "android-", "windows-", "native-"]
        .iter()
        .any(|prefix| decoder.starts_with(prefix))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn frame_identity_is_stable_and_preview_is_display_referred() {
        for (kind, classification) in [
            (0, InputClassification::Raster),
            (1, InputClassification::LinearRaw),
            (2, InputClassification::EmbeddedPreview),
        ] {
            let frame =
                PlatformFrameSource::from_kind(kind)
                    .unwrap()
                    .into_image(1, 1, vec![[0.; 3]]);
            assert_eq!(frame.classification, classification);
            assert_eq!(frame.scene_referred, kind == 1);
            assert!(requires_native_frame(&frame.decoder));
            #[cfg(target_vendor = "apple")]
            assert_eq!(
                frame.decoder,
                ["apple-imageio", "apple-raw", "apple-embedded-preview"][kind as usize]
            );
        }
        assert!(PlatformFrameSource::from_kind(3).is_err());
    }

    #[test]
    fn foreign_native_project_cannot_silently_use_a_raster_decoder() {
        use crate::{ImagingError, decode_saved_source};
        let err = decode_saved_source(
            std::path::Path::new("missing.jpg"),
            "android-raster",
            InputClassification::Raster,
            (1, 1),
        )
        .unwrap_err();
        assert!(matches!(err, ImagingError::Decode(_)));
    }
}
