use std::io::Cursor;

use fast_image_resize as fr;
use image::ImageFormat;
use ps_core::OutputFormat;

use crate::png::optimize_png;
use crate::ImagingError;

/// Converte o PNG bruto do CDP para o formato final solicitado.
pub fn encode_output(
    png_bytes: &[u8],
    format: OutputFormat,
    should_optimize_png: bool,
) -> Result<(Vec<u8>, &'static str), ImagingError> {
    match format {
        OutputFormat::Png => {
            if should_optimize_png {
                let optimized = optimize_png(png_bytes)?;
                if optimized.len() < png_bytes.len() {
                    return Ok((optimized, format.mime()));
                }
            }
            Ok((png_bytes.to_vec(), format.mime()))
        }
        OutputFormat::Webp => {
            let img = image::load_from_memory_with_format(png_bytes, ImageFormat::Png)?;
            let mut out = Cursor::new(Vec::new());
            img.write_to(&mut out, ImageFormat::WebP)?;
            Ok((out.into_inner(), format.mime()))
        }
    }
}

/// Gera uma thumbnail leve (WebP lossless) redimensionada via SIMD (`fast_image_resize`).
pub fn generate_thumbnail_webp(png_bytes: &[u8], max_width: u32) -> Result<Vec<u8>, ImagingError> {
    let img = image::load_from_memory_with_format(png_bytes, ImageFormat::Png)?.to_rgba8();
    let (src_w, src_h) = img.dimensions();

    let (dst_w, dst_h) = if src_w <= max_width || max_width == 0 {
        (src_w.max(1), src_h.max(1))
    } else {
        let ratio = max_width as f64 / src_w as f64;
        (max_width, ((src_h as f64 * ratio).round() as u32).max(1))
    };

    let src_image = fr::images::Image::from_vec_u8(src_w, src_h, img.into_raw(), fr::PixelType::U8x4)
        .map_err(|e| ImagingError::Resize(e.to_string()))?;

    let mut dst_image = fr::images::Image::new(dst_w, dst_h, fr::PixelType::U8x4);
    let mut resizer = fr::Resizer::new();
    let options = fr::ResizeOptions::new()
        .resize_alg(fr::ResizeAlg::Convolution(fr::FilterType::CatmullRom));
    resizer
        .resize(&src_image, &mut dst_image, &options)
        .map_err(|e| ImagingError::Resize(e.to_string()))?;

    let thumb_rgba = image::RgbaImage::from_raw(dst_w, dst_h, dst_image.into_vec())
        .ok_or_else(|| ImagingError::Resize("Falha ao criar RgbaImage da thumbnail".into()))?;
    let mut out = Cursor::new(Vec::new());
    image::DynamicImage::ImageRgba8(thumb_rgba).write_to(&mut out, ImageFormat::WebP)?;
    Ok(out.into_inner())
}
