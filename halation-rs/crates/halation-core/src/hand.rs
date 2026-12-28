pub struct Hand;

impl Hand {
    pub fn roll(n: i32) -> f64 {
        bump_value(n as u32) as f64
    }

    /// Smooth random movement from -1 to 1.
    pub fn bump(seed: i32, x: f64) -> f64 {
        let i = x.floor() as i32;
        let f = x - i as f64;
        let u = f * f * (3.0 - 2.0 * f);
        let a = Self::roll(seed.wrapping_mul(7919).wrapping_add(i));
        let b = Self::roll(seed.wrapping_mul(7919).wrapping_add(i + 1));
        (a + (b - a) * u) * 2.0 - 1.0
    }
}

fn bump_value(n: u32) -> f32 {
    let mut x = (n ^ 0x9E3779B9).wrapping_mul(0x85EBCA6B);
    x ^= x >> 13;
    x = x.wrapping_mul(0xC2B2AE35);
    x ^= x >> 16;
    x as f32 / 4294967296.0
}
