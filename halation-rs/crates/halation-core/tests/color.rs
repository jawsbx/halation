use halation_core::{clean_album, plain, ColorPicker, Pixels};
use image::GenericImageView;

fn parts(hex: i32) -> (i32, i32, i32) {
    (hex >> 16 & 255, hex >> 8 & 255, hex & 255)
}

fn cover(name: &str) -> Pixels {
    let path = std::path::Path::new(env!("CARGO_MANIFEST_DIR"))
        .join("../../../Halation/Spotify/PretendCovers")
        .join(format!("{name}.jpg"));
    let image = image::open(path).unwrap();
    let (width, height) = image.dimensions();
    let side = 64u32;
    let scale = side as f32 / width.min(height) as f32;
    let draw_w = width as f32 * scale;
    let draw_h = height as f32 * scale;
    let resized = image.resize_exact(draw_w.round() as u32, draw_h.round() as u32, image::imageops::FilterType::Triangle);
    let rgb = resized.to_rgb8();
    let ox = ((rgb.width() as i32 - side as i32) / 2).max(0) as u32;
    let oy = ((rgb.height() as i32 - side as i32) / 2).max(0) as u32;
    let mut red = Vec::new();
    let mut green = Vec::new();
    let mut blue = Vec::new();
    for y in 0..side {
        for x in 0..side {
            let p = rgb.get_pixel((ox + x).min(rgb.width() - 1), (oy + y).min(rgb.height() - 1));
            red.push(p[0] as f32 / 255.0);
            green.push(p[1] as f32 / 255.0);
            blue.push(p[2] as f32 / 255.0);
        }
    }
    Pixels::new(side as usize, red, green, blue)
}

fn painted(fill: impl Fn(usize, usize) -> (f32, f32, f32)) -> Pixels {
    let side = 64;
    let mut red = Vec::new();
    let mut green = Vec::new();
    let mut blue = Vec::new();
    for y in 0..side {
        for x in 0..side {
            let (r, g, b) = fill(x, y);
            red.push(r);
            green.push(g);
            blue.push(b);
        }
    }
    Pixels::new(side, red, green, blue)
}

#[test]
fn names_the_color_you_would() {
    let red = parts(ColorPicker::pick(&cover("up")).glow);
    let blue = parts(ColorPicker::pick(&cover("sea")).glow);
    let orange = parts(ColorPicker::pick(&cover("bloom")).glow);
    let purple = parts(ColorPicker::pick(&cover("kiln")).glow);
    assert!(red.0 > 3 * red.1);
    assert!(red.0 > 3 * red.2);
    assert!(blue.2 > blue.1 + 60);
    assert!(blue.1 > blue.0);
    assert!(orange.0 > orange.1 + 60);
    assert!(orange.1 > orange.2 + 30);
    assert!(purple.2 > purple.0 + 60);
    assert!(purple.0 > purple.1);
}

#[test]
fn black_and_white_gives_soft_white() {
    for (dark, light) in [(0.0, 1.0), (0.0, 0.06), (0.94, 1.0), (0.3, 0.7)] {
        let colors = ColorPicker::pick(&painted(|x, y| {
            let dx = x as f32 - 32.0;
            let dy = y as f32 - 32.0;
            let v = if dx * dx + dy * dy < 16.0 * 16.0 { light } else { dark };
            (v, v, v)
        }));
        assert!(colors.is_neutral);
        let c = parts(colors.glow);
        assert!(c.0.min(c.1).min(c.2) > 190);
    }
}

#[test]
fn small_vivid_title_beats_large_dull_area() {
    let colors = ColorPicker::pick(&painted(|x, y| {
        if (6..38).contains(&x) && (8..16).contains(&y) {
            (0.9, 0.05, 0.08)
        } else {
            (0.45, 0.4, 0.38)
        }
    }));
    let c = parts(colors.glow);
    assert!(c.0 > 180);
    assert!(c.1 < 70);
}

#[test]
fn names_are_cleaned_before_comparing() {
    for (from, to) in [
        ("Kiln (Deluxe Edition)", "Kiln"),
        ("Kiln [2011 Remaster]", "Kiln"),
        ("Kiln - Single", "Kiln"),
        ("Kiln - 2011 Remaster", "Kiln"),
        ("Kiln (Live)", "Kiln (Live)"),
        ("(Deluxe)", "(Deluxe)"),
    ] {
        assert_eq!(clean_album(from), to);
    }
    assert_eq!(plain("Beyoncé & Söhne!"), plain("beyonce and sohne"));
    assert_ne!(plain("静かな波"), "");
    assert_ne!(plain("÷"), "");
}
