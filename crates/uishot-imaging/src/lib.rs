pub mod archive;
pub mod encode;
pub mod png;
pub mod stitch;

pub use archive::create_zip_from_files;
pub use encode::{encode_output, fit_exact_png, generate_thumbnail_webp};
pub use png::{optimize_png, read_png_dimensions};
pub use stitch::stitch_vertical_pngs;

#[derive(Debug, thiserror::Error)]
pub enum ImagingError {
    #[error("Erro ao decodificar/codificar imagem: {0}")]
    Image(#[from] image::ImageError),
    #[error("Erro ao decodificar PNG: {0}")]
    PngDecode(#[from] ::png::DecodingError),
    #[error("Erro ao codificar PNG: {0}")]
    PngEncode(#[from] ::png::EncodingError),
    #[error("Erro ao redimensionar imagem: {0}")]
    Resize(String),
    #[error("Erro ao otimizar PNG: {0}")]
    Oxipng(String),
    #[error("Erro de ZIP: {0}")]
    Zip(#[from] zip::result::ZipError),
    #[error("Erro de IO: {0}")]
    Io(#[from] std::io::Error),
    #[error("Nenhum tile informado para stitch")]
    EmptyTiles,
    #[error("Tile PNG inválido ou sem header IHDR")]
    InvalidPngHeader,
}
