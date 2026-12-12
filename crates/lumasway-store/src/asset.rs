//! Paths and atomic publication for project-owned LUT and mask assets.
//! No directory or file component from a portable manifest may redirect I/O.

use crate::{StoreError, lut_asset};
use std::fs::{self, File};
use std::io::{ErrorKind, Write};
use std::path::{Path, PathBuf};

pub(super) fn is_digest(s: &str) -> bool {
    s.len() == 64 && s.bytes().all(|b| b.is_ascii_hexdigit())
}

pub(super) enum Asset {
    Lut,
    Mask,
}

impl Asset {
    fn checked_path(
        &self,
        root: &Path,
        relative: &str,
        digest: &str,
        create: bool,
    ) -> Result<PathBuf, StoreError> {
        let (directory, extension, invalid): (_, _, fn(String) -> StoreError) = match self {
            Self::Lut => (
                "luts",
                lut_asset::extension(Path::new(relative))?,
                StoreError::InvalidLut,
            ),
            Self::Mask => ("masks", "png", StoreError::InvalidMask),
        };
        if !is_digest(digest) || relative != format!("assets/{directory}/{digest}.{extension}") {
            return Err(invalid("Invalid project asset path".into()));
        }
        let mut path = root.to_path_buf();
        for part in ["assets", directory] {
            path.push(part);
            if create
                && let Err(error) = fs::create_dir(&path)
                && error.kind() != ErrorKind::AlreadyExists
            {
                return Err(error.into());
            }
            if !fs::symlink_metadata(&path)?.is_dir() {
                return Err(invalid("Expected a regular asset directory".into()));
            }
        }
        path.push(format!("{digest}.{extension}"));
        match fs::symlink_metadata(&path) {
            Ok(meta) if meta.is_file() => Ok(path),
            Ok(_) => Err(invalid("Expected a regular asset file".into())),
            Err(e) if create && e.kind() == ErrorKind::NotFound => Ok(path),
            Err(e) => Err(e.into()),
        }
    }

    pub(super) fn path(
        &self,
        root: &Path,
        relative: &str,
        digest: &str,
    ) -> Result<PathBuf, StoreError> {
        self.checked_path(root, relative, digest, false)
    }

    // Called under the project write lock. Reimporting repairs damaged files.
    pub(super) fn publish(
        &self,
        root: &Path,
        relative: &str,
        digest: &str,
        bytes: &[u8],
    ) -> Result<(), StoreError> {
        let dest = self.checked_path(root, relative, digest, true)?;
        let temp = dest.with_extension(format!("{}.tmp", std::process::id()));
        let mut output = File::create_new(&temp)?;
        let result = output
            .write_all(bytes)
            .and_then(|_| output.sync_all())
            .and_then(|_| fs::rename(&temp, &dest));
        if let Err(error) = result {
            let _ = fs::remove_file(&temp);
            return Err(error.into());
        }
        Ok(())
    }
}
