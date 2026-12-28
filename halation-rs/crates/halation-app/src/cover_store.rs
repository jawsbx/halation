use crate::cache::{tidy_folders, COVER_LIMIT};
use crate::http;
use halation_core::{AlbumColors, ColorPicker, Pixels};
use sha2::{Digest, Sha256};
use std::fs;
use std::path::{Path, PathBuf};

#[derive(Clone, Debug)]
pub struct StoredCover {
    pub key: String,
    pub width: u32,
    pub height: u32,
    pub colors: AlbumColors,
    pub pixels: Pixels,
}

pub struct CoverStore {
    folder: PathBuf,
    limit: u64,
    fetch: Box<dyn Fn(&str) -> Result<Vec<u8>, String> + Send>,
}

impl CoverStore {
    pub fn new(folder: PathBuf) -> Self {
        Self::with_fetch(folder, Box::new(|url| http::download(url)))
    }

    pub fn with_fetch(
        folder: PathBuf,
        fetch: Box<dyn Fn(&str) -> Result<Vec<u8>, String> + Send>,
    ) -> Self {
        Self {
            folder,
            limit: COVER_LIMIT,
            fetch,
        }
    }

    /// Downloads a cover, works out its colour, and saves the bytes. Cut-outs stay for later.
    pub fn load(&self, url: &str, at_least: u32) -> Result<StoredCover, String> {
        let place = self.place(url);
        let file = place.join("cover");
        let saved = fs::read(&file).ok();
        let data = if let Some(saved) = saved.clone() {
            saved
        } else {
            (self.fetch)(url)?
        };
        let image = image::load_from_memory(&data).map_err(|_| "not a picture".to_string())?;
        let width = image.width();
        let height = image.height();
        if width <= 40 || height <= 40 {
            let _ = fs::remove_file(&file);
            return Err("not a picture".into());
        }
        if width < at_least {
            return Err("too small".into());
        }
        if saved.is_none() {
            let _ = fs::create_dir_all(&place);
            let _ = fs::write(&file, &data);
            tidy_folders(&self.folder, self.limit);
        } else {
            let _ = filetime_touch(&place);
        }
        let pixels = pixels_from(&image, 64);
        Ok(StoredCover {
            key: url.to_string(),
            width,
            height,
            colors: ColorPicker::pick(&pixels),
            pixels,
        })
    }

    fn place(&self, url: &str) -> PathBuf {
        self.folder.join(cache_name(url))
    }
}

pub fn cache_name(text: &str) -> String {
    let hash = Sha256::digest(text.as_bytes());
    hash.iter()
        .take(16)
        .map(|byte| format!("{byte:02x}"))
        .collect()
}

pub fn pixels_from_rgba(image: &image::RgbaImage, side: u32) -> Pixels {
    pixels_from(&image::DynamicImage::ImageRgba8(image.clone()), side)
}

pub fn pixels_from(image: &image::DynamicImage, side: u32) -> Pixels {
    let small = image.resize_exact(side, side, image::imageops::FilterType::Triangle);
    let rgb = small.to_rgb8();
    let mut red = Vec::with_capacity((side * side) as usize);
    let mut green = Vec::with_capacity((side * side) as usize);
    let mut blue = Vec::with_capacity((side * side) as usize);
    for pixel in rgb.pixels() {
        red.push(pixel[0] as f32 / 255.0);
        green.push(pixel[1] as f32 / 255.0);
        blue.push(pixel[2] as f32 / 255.0);
    }
    Pixels::new(side as usize, red, green, blue)
}

pub fn decode_pixels(data: &[u8], side: u32) -> Option<(u32, u32, Pixels)> {
    let image = image::load_from_memory(data).ok()?;
    Some((image.width(), image.height(), pixels_from(&image, side)))
}

fn filetime_touch(path: &Path) -> std::io::Result<()> {
    let now = filetime_now();
    let _ = now;
    let marker = path.join("cover");
    if marker.exists() {
        let data = fs::read(&marker)?;
        fs::write(marker, data)?;
    }
    Ok(())
}

fn filetime_now() -> std::time::SystemTime {
    std::time::SystemTime::now()
}
