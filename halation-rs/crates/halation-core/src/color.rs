use crate::pixels::Pixels;

#[derive(Clone, Copy, Debug, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
pub struct AlbumColors {
    pub glow: i32,
    pub accent: i32,
    pub is_neutral: bool,
    pub is_pale: bool,
}

pub struct ColorPicker;

impl ColorPicker {
    pub const NO_COVER: AlbumColors = AlbumColors {
        glow: 0xDFE5F5,
        accent: 0xF3EAD7,
        is_neutral: true,
        is_pale: false,
    };

    pub fn pick(p: &Pixels) -> AlbumColors {
        let mut colors = choose(p);
        let mean_light = (0..p.red.len())
            .map(|i| lab(p.red[i] as f64, p.green[i] as f64, p.blue[i] as f64).0)
            .sum::<f64>()
            / p.red.len() as f64;
        colors.is_pale = mean_light > 0.78;
        colors
    }
}

#[derive(Clone, Copy)]
struct Dot {
    light: f64,
    vivid: f64,
    hue: f64,
    weight: f64,
}

fn choose(p: &Pixels) -> AlbumColors {
    let count = 36;
    let total = p.red.len();
    let mut bins: Vec<Vec<Dot>> = vec![Vec::new(); count];
    let mut vivid = 0;
    let mut paper: (f64, f64, f64) = (0.0, 0.0, 0.0);
    let mut deep = vec![0.0; count];
    for i in 0..total {
        let (light, a, b) = lab(p.red[i] as f64, p.green[i] as f64, p.blue[i] as f64);
        let strength = a.hypot(b);
        if light > 0.6 {
            paper.0 += a;
            paper.1 += b;
            paper.2 += 1.0;
        }
        if strength > 0.09 {
            vivid += 1;
        }
        if strength < 0.025 {
            continue;
        }
        let hue = (b.atan2(a) + 2.0 * std::f64::consts::PI).rem_euclid(2.0 * std::f64::consts::PI);
        if light > 0.1 && light < 0.55 {
            deep[(hue / (2.0 * std::f64::consts::PI) * count as f64) as usize % count] += 1.0;
        }
        if strength < 0.045 || light < 0.2 || light > 0.97 {
            continue;
        }
        bins[((hue / (2.0 * std::f64::consts::PI) * count as f64) as usize).min(count - 1)].push(Dot {
            light,
            vivid: strength,
            hue,
            weight: strength.powf(2.2),
        });
    }
    if (vivid as f64) / (total as f64) < 0.004 {
        let near = |k: usize| deep[(k + count - 1) % count] + deep[k] + deep[(k + 1) % count];
        let most = (0..count).max_by(|a, b| near(*a).partial_cmp(&near(*b)).unwrap()).unwrap();
        let sum: f64 = deep.iter().sum();
        if near(most) > 0.4 * total as f64 && near(most) > 0.75 * sum {
            let hue = (most as f64
                + 0.5
                + (deep[(most + 1) % count] - deep[(most + count - 1) % count]) / near(most))
                / count as f64
                * 2.0
                * std::f64::consts::PI;
            return AlbumColors {
                glow: hex(0.62, 0.13, hue),
                accent: 0xF3EAD7,
                is_neutral: false,
                is_pale: false,
            };
        }
        let a = paper.0 / paper.2.max(1.0_f64);
        let b = paper.1 / paper.2.max(1.0_f64);
        let strength = a.hypot(b);
        return AlbumColors {
            glow: if strength < 0.008 {
                0xDFE5F5
            } else {
                hex(0.88, (strength * 2.0).min(0.07), b.atan2(a))
            },
            accent: 0xF3EAD7,
            is_neutral: true,
            is_pale: false,
        };
    }
    let weights: Vec<f64> = bins.iter().map(|bin| bin.iter().map(|d| d.weight).sum()).collect();
    let score = |k: usize| {
        weights[(k + count - 1) % count] * 0.7 + weights[k] + weights[(k + 1) % count] * 0.7
    };
    let average = |k: usize| {
        let mut near: Vec<Dot> = [k + count - 1, k, k + 1]
            .into_iter()
            .flat_map(|i| bins[i % count].clone())
            .collect();
        near.sort_by(|a, b| b.vivid.partial_cmp(&a.vivid).unwrap());
        let take = 12.max((near.len() as f64 * 0.35) as usize).min(near.len());
        let best = &near[..take];
        let sum: f64 = best.iter().map(|d| d.weight).sum();
        let mean = |part: fn(&Dot) -> f64| best.iter().map(|d| part(d) * d.weight).sum::<f64>() / sum;
        (
            mean(|d| d.light),
            mean(|d| d.vivid),
            mean(|d| d.hue.sin()).atan2(mean(|d| d.hue.cos())),
        )
    };
    let first = (0..count)
        .max_by(|a, b| score(*a).partial_cmp(&score(*b)).unwrap())
        .unwrap();
    let main = average(first);
    let others: Vec<usize> = (0..count)
        .filter(|k| (*k as i32 - first as i32).unsigned_abs().min(count as u32 - (*k as i32 - first as i32).unsigned_abs()) >= 5)
        .collect();
    let second = others
        .iter()
        .copied()
        .max_by(|a, b| score(*a).partial_cmp(&score(*b)).unwrap())
        .unwrap();
    let has_second = score(second) > score(first) * 0.004 && bins[second].len() > total / 1000;
    let other = if has_second { average(second) } else { main };
    AlbumColors {
        glow: hex(main.0.clamp(0.56, 0.8), main.1.max(0.15), main.2),
        accent: if has_second {
            hex(other.0.clamp(0.62, 0.86), other.1.max(0.05), other.2)
        } else {
            hex(0.84, main.1.min(0.09), main.2)
        },
        is_neutral: false,
        is_pale: false,
    }
}

pub fn lab(red: f64, green: f64, blue: f64) -> (f64, f64, f64) {
    fn line(v: f64) -> f64 {
        if v <= 0.04045 {
            v / 12.92
        } else {
            ((v + 0.055) / 1.055).powf(2.4)
        }
    }
    let r = line(red);
    let g = line(green);
    let b = line(blue);
    let l = (0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b).cbrt();
    let m = (0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b).cbrt();
    let s = (0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b).cbrt();
    (
        0.2104542553 * l + 0.793617785 * m - 0.0040720468 * s,
        1.9779984951 * l - 2.428592205 * m + 0.4505937099 * s,
        0.0259040371 * l + 0.7827717662 * m - 0.808675766 * s,
    )
}

pub fn hex(light: f64, strength: f64, hue: f64) -> i32 {
    let mut c = strength;
    loop {
        let a = c * hue.cos();
        let b = c * hue.sin();
        let l = (light + 0.3963377774 * a + 0.2158037573 * b).powi(3);
        let m = (light - 0.1055613458 * a - 0.0638541728 * b).powi(3);
        let s = (light - 0.0894841775 * a - 1.291485548 * b).powi(3);
        let v = [
            4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s,
            -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
            -0.0041960863 * l - 0.7034186147 * m + 1.707614701 * s,
        ];
        if c <= 0.0 || v.iter().all(|x| *x >= -0.002 && *x <= 1.002) {
            return v.iter().fold(0, |acc, x| {
                let x = x.clamp(0.0, 1.0);
                let encoded = if x <= 0.0031308 {
                    12.92 * x
                } else {
                    1.055 * x.powf(1.0 / 2.4) - 0.055
                };
                (acc << 8) | (255.0 * encoded).round() as i32
            });
        }
        c -= 0.004;
    }
}
