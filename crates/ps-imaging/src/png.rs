use std::io::Cursor;

use png::{ColorType, Decoder, Transformations};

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

/// Converte uma scanline PNG já expandida para 8-bit (`EXPAND | STRIP_16`) em RGBA8.
pub(crate) fn decode_png_row_to_rgba(
    row: &[u8],
    color_type: ColorType,
    width: u32,
    dst: &mut [u8],
) {
    let w = width as usize;
    match color_type {
        ColorType::Rgba => {
            let n = (w * 4).min(row.len()).min(dst.len());
            dst[..n].copy_from_slice(&row[..n]);
        }
        ColorType::Rgb => {
            for x in 0..w {
                let s = x * 3;
                let d = x * 4;
                if s + 3 > row.len() || d + 4 > dst.len() {
                    break;
                }
                dst[d] = row[s];
                dst[d + 1] = row[s + 1];
                dst[d + 2] = row[s + 2];
                dst[d + 3] = 255;
            }
        }
        ColorType::GrayscaleAlpha => {
            for x in 0..w {
                let s = x * 2;
                let d = x * 4;
                if s + 2 > row.len() || d + 4 > dst.len() {
                    break;
                }
                let g = row[s];
                dst[d] = g;
                dst[d + 1] = g;
                dst[d + 2] = g;
                dst[d + 3] = row[s + 1];
            }
        }
        ColorType::Grayscale => {
            for x in 0..w {
                let d = x * 4;
                if x >= row.len() || d + 4 > dst.len() {
                    break;
                }
                let g = row[x];
                dst[d] = g;
                dst[d + 1] = g;
                dst[d + 2] = g;
                dst[d + 3] = 255;
            }
        }
        ColorType::Indexed => {
            // `Transformations::EXPAND` já expande paletas para RGB/RGBA.
            for x in 0..w {
                let s = x * 3;
                let d = x * 4;
                if s + 3 > row.len() || d + 4 > dst.len() {
                    break;
                }
                dst[d] = row[s];
                dst[d + 1] = row[s + 1];
                dst[d + 2] = row[s + 2];
                dst[d + 3] = 255;
            }
        }
    }
}

/// Decodifica somente as primeiras `max_height` linhas de um PNG em RGBA8,
/// evitando alocar a imagem inteira na RAM em páginas ultra-altas.
pub(crate) fn decode_png_top_rgba(
    png_bytes: &[u8],
    max_height: u32,
) -> Result<(u32, u32, Vec<u8>), ImagingError> {
    let mut decoder = Decoder::new(Cursor::new(png_bytes));
    decoder.set_transformations(Transformations::EXPAND | Transformations::STRIP_16);
    let mut reader = decoder.read_info()?;
    let color_type = reader.output_color_type().0;
    let width = reader.info().width.max(1);
    let total_height = reader.info().height.max(1);
    let rows_to_read = total_height.min(max_height.max(1));

    let row_bytes = width as usize * 4;
    let mut rgba = vec![0u8; row_bytes * rows_to_read as usize];
    for y in 0..rows_to_read as usize {
        let Some(row) = reader.next_row()? else {
            break;
        };
        let dst_start = y * row_bytes;
        let dst_end = dst_start + row_bytes;
        decode_png_row_to_rgba(row.data(), color_type, width, &mut rgba[dst_start..dst_end]);
    }

    Ok((width, rows_to_read, rgba))
}
