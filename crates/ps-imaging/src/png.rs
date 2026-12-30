use crate::ImagingError;

const PNG_SIGNATURE: &[u8; 8] = b"\x89PNG\r\n\x1a\n";

/// Lê width/height diretamente do chunk IHDR (bytes 16..24) sem decodificar pixels.
pub fn read_png_dimensions(bytes: &[u8]) -> Option<(u32, u32)> {
    if bytes.len() < 24 || &bytes[..8] != PNG_SIGNATURE || &bytes[12..16] != b"IHDR" {
        return None;
    }
    let width = u32::from_be_bytes([bytes[16], bytes[17], bytes[18], bytes[19]]);
    let height = u32::from_be_bytes([bytes[20], bytes[21], bytes[22], bytes[23]]);
    Some((width, height))
}

/// Otimiza PNG lossless com `oxipng` (preset rápido nível 2).
pub fn optimize_png(bytes: &[u8]) -> Result<Vec<u8>, ImagingError> {
    let opts = oxipng::Options::from_preset(2);
    oxipng::optimize_from_memory(bytes, &opts).map_err(|err| ImagingError::Oxipng(err.to_string()))
}
