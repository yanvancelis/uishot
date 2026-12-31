use std::fs;
use std::io::Cursor;

use image::{ImageFormat, Rgba, RgbaImage};
use uishot_core::OutputFormat;
use uishot_imaging::{
    create_zip_from_files, encode_output, generate_thumbnail_webp, read_png_dimensions,
    stitch_vertical_pngs,
};

fn sample_png(width: u32, height: u32, color: [u8; 4]) -> Vec<u8> {
    let img = RgbaImage::from_pixel(width, height, Rgba(color));
    let mut out = Cursor::new(Vec::new());
    image::DynamicImage::ImageRgba8(img)
        .write_to(&mut out, ImageFormat::Png)
        .unwrap();
    out.into_inner()
}

#[test]
fn ihdr_dimensions_match_without_decoding() {
    let raw = sample_png(123, 45, [10, 120, 240, 255]);
    assert_eq!(read_png_dimensions(&raw), Some((123, 45)));
    assert_eq!(read_png_dimensions(b"not-a-png"), None);
}

#[test]
fn encode_png_and_webp_and_thumbnail() {
    let raw = sample_png(800, 400, [30, 30, 35, 255]);
    let (png_out, png_mime) = encode_output(&raw, OutputFormat::Png, true).unwrap();
    assert_eq!(png_mime, "image/png");
    assert_eq!(read_png_dimensions(&png_out), Some((800, 400)));

    let (webp_out, webp_mime) = encode_output(&raw, OutputFormat::Webp, false).unwrap();
    assert_eq!(webp_mime, "image/webp");
    assert!(webp_out.starts_with(b"RIFF"));

    let thumb = generate_thumbnail_webp(&raw, 200).unwrap();
    let decoded = image::load_from_memory_with_format(&thumb, ImageFormat::WebP).unwrap();
    assert_eq!((decoded.width(), decoded.height()), (200, 100));
}

#[test]
fn zip_archive_stores_and_deduplicates_filenames() {
    let dir = std::env::temp_dir().join(format!("uishot-imaging-test-{}", std::process::id()));
    let _ = fs::remove_dir_all(&dir);
    fs::create_dir_all(&dir).unwrap();

    let p1 = dir.join("a.png");
    let p2 = dir.join("b.png");
    fs::write(&p1, sample_png(10, 10, [255, 0, 0, 255])).unwrap();
    fs::write(&p2, sample_png(10, 10, [0, 255, 0, 255])).unwrap();

    let zip_path = dir.join("out.zip");
    let size = create_zip_from_files(
        &[("shot.png".into(), p1), ("shot.png".into(), p2)],
        &zip_path,
    )
    .unwrap();
    assert!(size > 0);

    let archive_file = fs::File::open(&zip_path).unwrap();
    let mut archive = zip::ZipArchive::new(archive_file).unwrap();
    assert_eq!(archive.len(), 2);
    let names: Vec<String> = (0..archive.len())
        .map(|i| archive.by_index(i).unwrap().name().to_string())
        .collect();
    assert!(names.contains(&"shot.png".to_string()));
    assert!(names.contains(&"shot_2.png".to_string()));

    let _ = fs::remove_dir_all(&dir);
}

#[test]
fn stitch_combines_vertical_tiles() {
    let t1 = sample_png(50, 20, [255, 0, 0, 255]);
    let t2 = sample_png(50, 30, [0, 0, 255, 255]);
    let stitched = stitch_vertical_pngs(&[t1, t2]).unwrap();
    assert_eq!(read_png_dimensions(&stitched), Some((50, 50)));
}

#[test]
fn ultra_tall_thumbnail_crops_top_within_webp_limit() {
    let tall = sample_png(780, 20_000, [20, 20, 24, 255]);
    let thumb = generate_thumbnail_webp(&tall, 640).unwrap();
    let decoded = image::load_from_memory_with_format(&thumb, ImageFormat::WebP).unwrap();
    assert!(decoded.width() <= 640);
    assert!(decoded.height() <= 1280);
}

fn streaming_solid_png(width: u32, height: u32, rgba: [u8; 4]) -> Vec<u8> {
    use std::io::Write;
    let mut out = Vec::new();
    {
        let mut encoder = png::Encoder::new(&mut out, width, height);
        encoder.set_color(png::ColorType::Rgba);
        encoder.set_depth(png::BitDepth::Eight);
        encoder.set_compression(png::Compression::Fast);
        let mut writer = encoder.write_header().unwrap();
        let mut stream = writer.stream_writer().unwrap();
        let mut row = vec![0u8; width as usize * 4];
        for px in row.as_chunks_mut::<4>().0 {
            px.copy_from_slice(&rgba);
        }
        for _ in 0..height {
            stream.write_all(&row).unwrap();
        }
        stream.finish().unwrap();
    }
    out
}

#[test]
fn giant_image_over_512mib_stitches_and_thumbnails_without_memory_limit() {
    // 4320 × 34000 RGBA = ~587 MiB descomprimido (acima do limite padrão de 512 MiB da crate image).
    let t1 = streaming_solid_png(4320, 17_000, [12, 12, 16, 255]);
    let t2 = streaming_solid_png(4320, 17_000, [24, 24, 30, 255]);
    let stitched = stitch_vertical_pngs(&[t1, t2]).unwrap();
    assert_eq!(read_png_dimensions(&stitched), Some((4320, 34_000)));

    let thumb = generate_thumbnail_webp(&stitched, 640).unwrap();
    let decoded = image::load_from_memory_with_format(&thumb, ImageFormat::WebP).unwrap();
    assert_eq!((decoded.width(), decoded.height()), (640, 1280));
}
