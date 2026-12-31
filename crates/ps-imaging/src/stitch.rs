use std::io::{Cursor, Write};

use png::{BitDepth, ColorType, Compression, Decoder, Encoder, Transformations};

use crate::png::{decode_png_row_to_rgba, read_png_dimensions};
use crate::ImagingError;

/// Concatena tiles PNG verticalmente em streaming linha-a-linha,
/// evitando alocar todos os pixels RGBA na RAM em páginas gigantes (> 512 MiB).
pub fn stitch_vertical_pngs(tiles: &[Vec<u8>]) -> Result<Vec<u8>, ImagingError> {
    if tiles.is_empty() {
        return Err(ImagingError::EmptyTiles);
    }
    if tiles.len() == 1 {
        return Ok(tiles[0].clone());
    }

    let mut max_w = 0u32;
    let mut total_h = 0u32;
    for raw in tiles {
        let (w, h) = read_png_dimensions(raw).ok_or(ImagingError::InvalidPngHeader)?;
        max_w = max_w.max(w);
        total_h = total_h.saturating_add(h);
    }
    if max_w == 0 || total_h == 0 {
        return Err(ImagingError::InvalidPngHeader);
    }

    let mut out = Vec::new();
    {
        let mut encoder = Encoder::new(&mut out, max_w, total_h);
        encoder.set_color(ColorType::Rgba);
        encoder.set_depth(BitDepth::Eight);
        encoder.set_compression(Compression::Fast);
        let mut writer = encoder.write_header()?;
        let mut stream = writer.stream_writer()?;

        let row_bytes = max_w as usize * 4;
        let mut row_rgba = vec![0u8; row_bytes];

        for raw in tiles {
            let mut decoder = Decoder::new(Cursor::new(raw));
            decoder.set_transformations(Transformations::EXPAND | Transformations::STRIP_16);
            let mut reader = decoder.read_info()?;
            let color_type = reader.output_color_type().0;
            let tile_w = reader.info().width;

            while let Some(row) = reader.next_row()? {
                if tile_w < max_w {
                    row_rgba.fill(0);
                }
                decode_png_row_to_rgba(row.data(), color_type, tile_w, &mut row_rgba);
                stream.write_all(&row_rgba)?;
            }
        }

        stream.finish()?;
    }

    Ok(out)
}
