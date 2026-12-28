/// The light's tail, the same 64-step table as LightTail in the Swift app.
pub fn core() -> [f32; 64] {
    table(|k| 0.07 + 0.30 * k * k)
}

pub fn soft() -> [f32; 64] {
    table(|k| (0.07 + 0.30 * k * k) * 2.1 + 0.04).map(|v| v.min(1.0))
}

fn table(strength: impl Fn(f64) -> f64) -> [f32; 64] {
    let pieces: Vec<(f64, f64)> = (0..12)
        .map(|i| {
            let length = 300.0 * (1.0 - i as f64 / 12.0).powf(1.7) + 6.0;
            let depth = -(1.0 - strength(i as f64 / 11.0).min(0.999)).ln();
            (length, depth)
        })
        .collect();
    let mut points = vec![(330.0, 0.0)];
    let mut sum = 0.0;
    for (length, depth) in pieces {
        points.push((length, sum + depth / 2.0));
        sum += depth;
    }
    points.push((0.0, sum));
    let mut out = [0.0; 64];
    for i in 0..64 {
        let at = i as f64 / 63.0 * 330.0;
        let mut value = 0.0;
        for j in 1..points.len() {
            if points[j].0 <= at {
                let a = points[j];
                let b = points[j - 1];
                let part = if b.0 == a.0 { 0.0 } else { (at - a.0) / (b.0 - a.0) };
                value = 1.0 - (-(a.1 + (b.1 - a.1) * part)).exp();
                break;
            }
        }
        out[i] = value as f32;
    }
    out
}

pub fn packed(table: &[f32; 64]) -> [[f32; 4]; 16] {
    let mut out = [[0.0; 4]; 16];
    for i in 0..64 {
        out[i / 4][i % 4] = table[i];
    }
    out
}
