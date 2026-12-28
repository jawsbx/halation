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
