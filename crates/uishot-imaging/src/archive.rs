use std::collections::HashMap;
use std::fs::File;
use std::io;
use std::path::{Path, PathBuf};

use zip::write::SimpleFileOptions;
use zip::{CompressionMethod, ZipWriter};

use crate::ImagingError;

/// Cria um arquivo ZIP em streaming usando `Stored` para PNG/WebP (já comprimidos).
/// Deduplica nomes automaticamente (`_2`, `_3`, ...). Retorna o tamanho final do ZIP.
pub fn create_zip_from_files(
    entries: &[(String, PathBuf)],
    dest: &Path,
) -> Result<u64, ImagingError> {
    if let Some(parent) = dest.parent() {
        std::fs::create_dir_all(parent)?;
    }
    let file = File::create(dest)?;
    let mut writer = ZipWriter::new(file);
    let options = SimpleFileOptions::default().compression_method(CompressionMethod::Stored);

    let mut used: HashMap<String, usize> = HashMap::new();
    for (desired_name, path) in entries {
        let count = used.entry(desired_name.clone()).or_insert(0);
        *count += 1;
        let final_name = if *count == 1 {
            desired_name.clone()
        } else if let Some((stem, ext)) = desired_name.rsplit_once('.') {
            format!("{stem}_{}.{ext}", *count)
        } else {
            format!("{desired_name}_{}", *count)
        };

        writer.start_file(final_name, options)?;
        let mut src = File::open(path)?;
        io::copy(&mut src, &mut writer)?;
    }

    let file = writer.finish()?;
    Ok(file.metadata()?.len())
}
