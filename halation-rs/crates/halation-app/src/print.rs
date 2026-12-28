use halation_core::{ArtShape, ColorPicker, Hand, RoomLayout};
use image::{Rgba, RgbaImage};

/// Torn print of the cover, plus a soft blurred copy for the room's background.
pub struct Print {
    pub picture: RgbaImage,
    pub soft: RgbaImage,
}

pub fn torn_print(layout: RoomLayout, cover: &RgbaImage, glow: i32) -> Print {
    let width = layout.width.round().max(1.0) as u32;
    let height = layout.height.round().max(1.0) as u32;
    let mut picture = RgbaImage::from_pixel(width, height, Rgba([0, 0, 0, 0]));
    let art = ArtShape::default();
    let place = layout.print(&art);
    let glow = rgb(glow);
    for y in 0..height {
        let edge = layout.edge(y as f64, 3);
        for x in 0..width {
            let xf = x as f64;
            let mut pixel = Rgba([0, 0, 0, 0]);
            // Soft shadow, then two paper lips, then the cover clipped to the tear.
            if xf > edge - 48.0 && xf < edge {
                let shade = ((edge - xf) / 48.0) as f32;
                pixel = Rgba([0, 0, 0, (shade * 90.0) as u8]);
            }
            if xf >= edge - 22.0 {
                pixel = over(Rgba([glow[0], glow[1], glow[2], 70]), pixel);
            }
            if xf >= edge - 11.0 {
                pixel = over(Rgba([235, 225, 204, 40]), pixel);
            }
            if xf >= edge {
                let u = ((xf - place.x) / place.width).clamp(0.0, 1.0);
                let v = (y as f64 / place.height).clamp(0.0, 1.0);
                pixel = sample(cover, u, v);
            }
            picture.put_pixel(x, y, pixel);
        }
    }
    Print {
        soft: blur(&picture, 18),
        picture,
    }
}

pub fn paper_print(layout: RoomLayout) -> Print {
    let cream = RgbaImage::from_pixel(1280, 1280, Rgba([235, 225, 204, 255]));
    torn_print(layout, &cream, ColorPicker::NO_COVER.glow)
}

pub fn collage(cover: &RgbaImage, width: u32, height: u32) -> RgbaImage {
    let mut out = RgbaImage::new(width, height);
    for y in 0..height {
        for x in 0..width {
            let u = x as f64 / width as f64;
            let v = y as f64 / height as f64;
            out.put_pixel(x, y, sample(cover, u, v));
        }
    }
    out
}

fn sample(image: &RgbaImage, u: f64, v: f64) -> Rgba<u8> {
    let x = ((u * image.width() as f64) as u32).min(image.width().saturating_sub(1));
    let y = ((v * image.height() as f64) as u32).min(image.height().saturating_sub(1));
    *image.get_pixel(x, y)
}

fn over(top: Rgba<u8>, under: Rgba<u8>) -> Rgba<u8> {
    let a = top[3] as f32 / 255.0;
    let mut out = [0u8; 4];
    for i in 0..3 {
        out[i] = (top[i] as f32 * a + under[i] as f32 * (1.0 - a)) as u8;
    }
    out[3] = ((a + under[3] as f32 / 255.0 * (1.0 - a)) * 255.0) as u8;
    Rgba(out)
}

fn blur(image: &RgbaImage, radius: u32) -> RgbaImage {
    let small = image::imageops::resize(
        image,
        (image.width() / 4).max(1),
        (image.height() / 4).max(1),
        image::imageops::FilterType::Triangle,
    );
    let blurred = image::imageops::blur(&small, radius as f32);
    image::imageops::resize(
        &blurred,
        image.width(),
        image.height(),
        image::imageops::FilterType::Triangle,
    )
}

fn rgb(hex: i32) -> [u8; 3] {
    [
        ((hex >> 16) & 255) as u8,
        ((hex >> 8) & 255) as u8,
        (hex & 255) as u8,
    ]
}

pub fn fibre(size: u32) -> RgbaImage {
    let mut image = RgbaImage::new(size, size);
    for y in 0..size {
        for x in 0..size {
            let n = Hand::bump(3, x as f64 / 7.0) * 0.5 + Hand::bump(9, y as f64 / 5.0) * 0.5;
            let v = (180.0 + n * 40.0).clamp(0.0, 255.0) as u8;
            image.put_pixel(x, y, Rgba([v, v, v, 255]));
        }
    }
    image
}

pub fn grain(size: u32) -> RgbaImage {
    let mut image = RgbaImage::new(size, size);
    for y in 0..size {
        for x in 0..size {
            let n = Hand::roll((x as i32).wrapping_mul(374761393).wrapping_add(y as i32));
            let v = (n * 255.0) as u8;
            image.put_pixel(x, y, Rgba([v, v, v, 255]));
        }
    }
    image
}
