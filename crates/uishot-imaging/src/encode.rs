use std::io::Cursor;

use fast_image_resize as fr;
use image::{ImageFormat, ImageReader, Limits};
use uishot_core::OutputFormat;

use crate::png::{decode_png_top_rgba, optimize_png, read_png_dimensions};
use crate::ImagingError;

const MAX_WEBP_DIMENSION: u32 = 16_383;
const MAX_DECODE_ALLOC_BYTES: u64 = 2 * 1024 * 1024 * 1024; // 2 GiB para casos válidos dentro do limite WebP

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
            if let Some((w, h)) = read_png_dimensions(png_bytes) {
                if w > MAX_WEBP_DIMENSION || h > MAX_WEBP_DIMENSION {
                    return Err(ImagingError::Resize(
                        "WebP suporta no máximo 16383px por lado; use formato PNG para páginas muito longas".into(),
                    ));
                }
            }
            let mut reader = ImageReader::with_format(Cursor::new(png_bytes), ImageFormat::Png);
            let mut limits = Limits::default();
            limits.max_alloc = Some(MAX_DECODE_ALLOC_BYTES);
            reader.limits(limits);
            let img = reader.decode()?;
            if img.width() > MAX_WEBP_DIMENSION || img.height() > MAX_WEBP_DIMENSION {
                return Err(ImagingError::Resize(
                    "WebP suporta no máximo 16383px por lado; use formato PNG para páginas muito longas".into(),
                ));
            }
            let mut out = Cursor::new(Vec::new());
            img.write_to(&mut out, ImageFormat::WebP)?;
            Ok((out.into_inner(), format.mime()))
        }
    }
}

/// Gera uma thumbnail leve (WebP lossless) redimensionada via SIMD (`fast_image_resize`).
/// Decodifica em streaming apenas o topo da imagem (`src_h <= src_w * 2`), evitando
/// estourar o limite de 512 MiB da crate `image` em páginas ultra-altas 2×/3×.
pub fn generate_thumbnail_webp(png_bytes: &[u8], max_width: u32) -> Result<Vec<u8>, ImagingError> {
    let max_crop_h = read_png_dimensions(png_bytes)
        .map(|(w, _)| w.max(1).saturating_mul(2))
        .unwrap_or(2_880);

    let (src_w, src_h, raw_rgba) = decode_png_top_rgba(png_bytes, max_crop_h)?;

    let (dst_w, dst_h) = if src_w <= max_width || max_width == 0 {
        (src_w.max(1), src_h.max(1))
    } else {
        let ratio = max_width as f64 / src_w as f64;
        (max_width, ((src_h as f64 * ratio).round() as u32).max(1))
    };
    let (dst_w, dst_h) = (dst_w.min(MAX_WEBP_DIMENSION), dst_h.min(MAX_WEBP_DIMENSION));

    let src_image = fr::images::Image::from_vec_u8(src_w, src_h, raw_rgba, fr::PixelType::U8x4)
        .map_err(|e| ImagingError::Resize(e.to_string()))?;

    let mut dst_image = fr::images::Image::new(dst_w, dst_h, fr::PixelType::U8x4);
    let mut resizer = fr::Resizer::new();
    let options =
        fr::ResizeOptions::new().resize_alg(fr::ResizeAlg::Convolution(fr::FilterType::CatmullRom));
    resizer
        .resize(&src_image, &mut dst_image, &options)
        .map_err(|e| ImagingError::Resize(e.to_string()))?;

    let thumb_rgba = image::RgbaImage::from_raw(dst_w, dst_h, dst_image.into_vec())
        .ok_or_else(|| ImagingError::Resize("Falha ao criar RgbaImage da thumbnail".into()))?;
    let mut out = Cursor::new(Vec::new());
    image::DynamicImage::ImageRgba8(thumb_rgba).write_to(&mut out, ImageFormat::WebP)?;
    Ok(out.into_inner())
}

/// Garante que o PNG final tenha exatamente `(target_w, target_h)` pixels.
/// Fast-path zero-custo quando as dimensões já conferem (caso comum).
pub fn fit_exact_png(
    png_bytes: &[u8],
    target_w: u32,
    target_h: u32,
) -> Result<Vec<u8>, ImagingError> {
    if read_png_dimensions(png_bytes) == Some((target_w, target_h)) {
        return Ok(png_bytes.to_vec());
    }

    let mut reader = ImageReader::with_format(Cursor::new(png_bytes), ImageFormat::Png);
    let mut limits = Limits::default();
    limits.max_alloc = Some(MAX_DECODE_ALLOC_BYTES);
    reader.limits(limits);
    let img = reader.decode()?.to_rgba8();
    let (src_w, src_h) = img.dimensions();
    if src_w == target_w && src_h == target_h {
        return Ok(png_bytes.to_vec());
    }

    let src_image =
        fr::images::Image::from_vec_u8(src_w, src_h, img.into_raw(), fr::PixelType::U8x4)
            .map_err(|e| ImagingError::Resize(e.to_string()))?;
    let mut dst_image =
        fr::images::Image::new(target_w.max(1), target_h.max(1), fr::PixelType::U8x4);
    let mut resizer = fr::Resizer::new();
    let options =
        fr::ResizeOptions::new().resize_alg(fr::ResizeAlg::Convolution(fr::FilterType::CatmullRom));
    resizer
        .resize(&src_image, &mut dst_image, &options)
        .map_err(|e| ImagingError::Resize(e.to_string()))?;

    let resized =
        image::RgbaImage::from_raw(target_w.max(1), target_h.max(1), dst_image.into_vec())
            .ok_or_else(|| {
                ImagingError::Resize("Falha ao criar RgbaImage redimensionada".into())
            })?;
    let mut out = Cursor::new(Vec::new());
    image::DynamicImage::ImageRgba8(resized).write_to(&mut out, ImageFormat::Png)?;
    Ok(out.into_inner())
}
