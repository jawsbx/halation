use fontdue::{Font, FontSettings};
use image::{Rgba, RgbaImage};

const FIGTREE: &[u8] = include_bytes!("../../../../Halation/Resources/Figtree.ttf");

pub struct Type {
    font: Font,
}

impl Type {
    pub fn load() -> Self {
        let font = Font::from_bytes(FIGTREE, FontSettings::default()).expect("Figtree");
        Self { font }
    }

    pub fn draw(&self, canvas: &mut RgbaImage, text: &str, x: f32, y: f32, size: f32, color: [u8; 4]) {
        let mut pen = x;
        for ch in text.chars() {
            let (metrics, bitmap) = self.font.rasterize(ch, size);
            let top = y + size - metrics.height as f32 - metrics.ymin as f32;
            for row in 0..metrics.height {
                for col in 0..metrics.width {
                    let cover = bitmap[row * metrics.width + col];
                    if cover == 0 {
                        continue;
                    }
                    let px = pen as i32 + metrics.xmin + col as i32;
                    let py = top as i32 + row as i32;
                    if px < 0 || py < 0 || px >= canvas.width() as i32 || py >= canvas.height() as i32 {
                        continue;
                    }
                    let alpha = (cover as u16 * color[3] as u16 / 255) as u8;
                    let under = canvas.get_pixel(px as u32, py as u32);
                    let a = alpha as f32 / 255.0;
                    let mut out = [0u8; 4];
                    for i in 0..3 {
                        out[i] = (color[i] as f32 * a + under[i] as f32 * (1.0 - a)) as u8;
                    }
                    out[3] = ((a + under[3] as f32 / 255.0 * (1.0 - a)) * 255.0) as u8;
                    canvas.put_pixel(px as u32, py as u32, Rgba(out));
                }
            }
            pen += metrics.advance_width;
        }
    }

    pub fn width(&self, text: &str, size: f32) -> f32 {
        text.chars()
            .map(|ch| self.font.metrics(ch, size).advance_width)
            .sum()
    }

    /// Draws one lyric word with its rise, pop, sweep, blur, and glow.
    pub fn draw_word(
        &self,
        canvas: &mut RgbaImage,
        text: &str,
        x: f32,
        y: f32,
        size: f32,
        color: [u8; 4],
        look: &halation_core::WordLook,
        line_blur: f32,
        glow: [u8; 3],
    ) -> f32 {
        let scale = look.scale.max(0.2) as f32;
        let drawn = size * scale;
        let width = self.width(text, drawn).ceil().max(1.0) as u32 + 8;
        let height = (drawn * 1.6).ceil().max(1.0) as u32;
        let mut glyph = RgbaImage::from_pixel(width, height, Rgba([0, 0, 0, 0]));
        let alpha = (look.opacity * look.bright * color[3] as f64 / 255.0).clamp(0.0, 1.0);
        self.draw(&mut glyph, text, 4.0, drawn * 0.15, drawn, [color[0], color[1], color[2], 255]);
        let blur = ((look.blur as f32) + line_blur).max(0.0);
        if blur > 0.4 {
            glyph = blur_image(&glyph, blur);
        }
        let left = x - (drawn - size) * 0.5;
        let top = y + look.lift as f32 * (size / 28.0) - drawn * 0.15;
        if look.glow > 0.01 {
            let mut halo = glyph.clone();
            for pixel in halo.pixels_mut() {
                let a = pixel[3];
                *pixel = Rgba([glow[0], glow[1], glow[2], a]);
            }
            let halo = blur_image(&halo, (size * 0.28).max(2.0));
            blit(canvas, &halo, left, top, (look.glow as f32) * alpha as f32);
        }
        let sweep = look.sweep.unwrap_or(1.0) as f32;
        if sweep < 0.999 {
            blit(canvas, &glyph, left, top, alpha as f32 * 0.24);
            blit_clip(canvas, &glyph, left, top, alpha as f32, sweep);
        } else {
            blit(canvas, &glyph, left, top, alpha as f32);
        }
        self.width(text, size) + size * 0.28
    }

    /// Draws wrapped lines and returns the height used.
    pub fn draw_wrapped(&self, canvas: &mut RgbaImage, text: &str, x: f32, y: f32, size: f32, width: f32, color: [u8; 4]) -> f32 {
        let mut line = String::new();
        let mut top = y;
        let step = size * 1.15;
        for word in text.split_whitespace() {
            let next = if line.is_empty() { word.to_string() } else { format!("{line} {word}") };
            if !line.is_empty() && self.width(&next, size) > width {
                self.draw(canvas, &line, x, top, size, color);
                top += step;
                line = word.to_string();
            } else {
                line = next;
            }
        }
        if !line.is_empty() {
            self.draw(canvas, &line, x, top, size, color);
            top += step;
        }
        top - y
    }
}

fn blit(canvas: &mut RgbaImage, glyph: &RgbaImage, x: f32, y: f32, opacity: f32) {
    blit_clip(canvas, glyph, x, y, opacity, 1.0);
}

fn blit_clip(canvas: &mut RgbaImage, glyph: &RgbaImage, x: f32, y: f32, opacity: f32, sweep: f32) {
    let cut = (glyph.width() as f32 * sweep.clamp(0.0, 1.0)) as u32;
    for row in 0..glyph.height() {
        for col in 0..cut.min(glyph.width()) {
            let src = glyph.get_pixel(col, row);
            if src[3] == 0 {
                continue;
            }
            let px = x as i32 + col as i32;
            let py = y as i32 + row as i32;
            if px < 0 || py < 0 || px >= canvas.width() as i32 || py >= canvas.height() as i32 {
                continue;
            }
            let alpha = (src[3] as f32 / 255.0) * opacity.clamp(0.0, 1.0);
            let under = canvas.get_pixel(px as u32, py as u32);
            let mut out = [0u8; 4];
            for i in 0..3 {
                out[i] = (src[i] as f32 * alpha + under[i] as f32 * (1.0 - alpha)) as u8;
            }
            out[3] = ((alpha + under[3] as f32 / 255.0 * (1.0 - alpha)) * 255.0) as u8;
            canvas.put_pixel(px as u32, py as u32, Rgba(out));
        }
    }
}

fn blur_image(image: &RgbaImage, radius: f32) -> RgbaImage {
    let radius = radius.round().clamp(1.0, 18.0) as i32;
    let mut out = image.clone();
    for y in 0..image.height() as i32 {
        for x in 0..image.width() as i32 {
            let mut sum = [0u32; 4];
            let mut count = 0u32;
            for oy in -radius..=radius {
                for ox in -radius..=radius {
                    let sx = x + ox;
                    let sy = y + oy;
                    if sx < 0 || sy < 0 || sx >= image.width() as i32 || sy >= image.height() as i32 {
                        continue;
                    }
                    let pixel = image.get_pixel(sx as u32, sy as u32);
                    for i in 0..4 {
                        sum[i] += pixel[i] as u32;
                    }
                    count += 1;
                }
            }
            if count > 0 {
                out.put_pixel(
                    x as u32,
                    y as u32,
                    Rgba([
                        (sum[0] / count) as u8,
                        (sum[1] / count) as u8,
                        (sum[2] / count) as u8,
                        (sum[3] / count) as u8,
                    ]),
                );
            }
        }
    }
    out
}
