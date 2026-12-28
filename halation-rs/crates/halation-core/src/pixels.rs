/// A cover as separate red, green and blue, in ordinary sRGB from 0 to 1.
#[derive(Clone, Debug)]
pub struct Pixels {
    pub side: usize,
    pub red: Vec<f32>,
    pub green: Vec<f32>,
    pub blue: Vec<f32>,
}

impl Pixels {
    pub fn new(side: usize, red: Vec<f32>, green: Vec<f32>, blue: Vec<f32>) -> Self {
        Self {
            side,
            red,
            green,
            blue,
        }
    }

    pub fn filled(side: usize, r: f32, g: f32, b: f32) -> Self {
        let n = side * side;
        Self {
            side,
            red: vec![r; n],
            green: vec![g; n],
            blue: vec![b; n],
        }
    }
}
