use std::io::Cursor;

use image::{GenericImage, ImageFormat, RgbaImage};

use crate::ImagingError;

/// Concatena tiles PNG verticalmente em um único PNG (fallback para páginas > 16384px).
pub fn stitch_vertical_pngs(tiles: &[Vec<u8>]) -> Result<Vec<u8>, ImagingError> {
    if tiles.is_empty() {
        return Err(ImagingError::EmptyTiles);
    }
    if tiles.len() == 1 {
        return Ok(tiles[0].clone());
    }

    let mut decoded = Vec::with_capacity(tiles.len());
    let mut max_w = 0u32;
    let mut total_h = 0u32;

    for raw in tiles {
        let img = image::load_from_memory_with_format(raw, ImageFormat::Png)?.to_rgba8();
        max_w = max_w.max(img.width());
        total_h = total_h.saturating_add(img.height());
        decoded.push(img);
    }

    let mut canvas = RgbaImage::new(max_w, total_h);
    let mut y = 0u32;
    for tile in decoded {
        canvas.copy_from(&tile, 0, y)?;
        y += tile.height();
    }

    let mut out = Cursor::new(Vec::new());
    image::DynamicImage::ImageRgba8(canvas).write_to(&mut out, ImageFormat::Png)?;
    Ok(out.into_inner())
}
