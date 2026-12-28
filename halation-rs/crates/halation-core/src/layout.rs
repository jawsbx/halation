use crate::hand::Hand;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum RoomScene {
    Cover,
    Words,
    Collage,
}

impl RoomScene {
    pub const ALL: [Self; 3] = [Self::Cover, Self::Words, Self::Collage];

    pub fn raw(self) -> &'static str {
        match self {
            Self::Cover => "Cover",
            Self::Words => "Words",
            Self::Collage => "Collage",
        }
    }
}

#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Rect {
    pub x: f64,
    pub y: f64,
    pub width: f64,
    pub height: f64,
}

impl Rect {
    pub fn new(x: f64, y: f64, width: f64, height: f64) -> Self {
        Self {
            x,
            y,
            width,
            height,
        }
    }
    pub fn min_x(self) -> f64 {
        self.x
    }
    pub fn min_y(self) -> f64 {
        self.y
    }
    pub fn max_x(self) -> f64 {
        self.x + self.width
    }
    pub fn max_y(self) -> f64 {
        self.y + self.height
    }
    pub fn mid_x(self) -> f64 {
        self.x + self.width / 2.0
    }
    pub fn mid_y(self) -> f64 {
        self.y + self.height / 2.0
    }
}

#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Edges {
    pub top: bool,
    pub right: bool,
    pub bottom: bool,
    pub left: bool,
}

/// The shapes on a cover that the layout cares about, in cover pixels.
#[derive(Clone, Debug, PartialEq)]
pub struct ArtShape {
    pub center: (f64, f64),
    pub box_: Rect,
    pub outline_top: f64,
    pub title_box: Option<Rect>,
    pub face: Option<Rect>,
    pub edges: Edges,
    pub has_cutout: bool,
}

impl Default for ArtShape {
    fn default() -> Self {
        Self {
            center: (640.0, 640.0),
            box_: Rect::new(0.0, 0.0, 1280.0, 1280.0),
            outline_top: 0.0,
            title_box: None,
            face: None,
            edges: Edges::default(),
            has_cutout: false,
        }
    }
}

impl ArtShape {
    pub fn has_title(&self) -> bool {
        self.title_box.is_some()
    }
    pub fn shows_face_later(&self) -> bool {
        self.has_title() && self.face.is_some()
    }
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Place {
    pub scale: f64,
    pub x: f64,
    pub y: f64,
}

/// Where everything sits. The design is 1280 × 720.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct RoomLayout {
    pub width: f64,
    pub height: f64,
    pub scale: f64,
}

impl RoomLayout {
    pub fn new(pixel_width: f64, pixel_height: f64) -> Self {
        let scale = (pixel_width / 1280.0).min(pixel_height / 720.0).max(0.01);
        Self {
            width: pixel_width / scale,
            height: pixel_height / scale,
            scale,
        }
    }

    pub fn extra(&self) -> f64 {
        self.width - 1280.0
    }
    pub fn tear(&self) -> f64 {
        604.0 + self.extra()
    }
    pub const LEAN: f64 = 0.035;

    pub fn edge(&self, y: f64, seed: i32) -> f64 {
        self.tear()
            + (y - self.height / 2.0) * Self::LEAN
            + Hand::bump(seed, y / 190.0) * 15.0
            + Hand::bump(seed + 1, y / 64.0) * 5.0
            + Hand::bump(seed + 2, y / 27.0) * 1.6
    }

    pub fn print(&self, art: &ArtShape) -> Rect {
        let hidden = self.height - (self.width - self.tear());
        let spare = art
            .title_box
            .map(|title| (1280.0 - title.max_x()) / 1280.0 * self.height - 14.0)
            .unwrap_or(f64::INFINITY);
        Rect::new(
            self.width - self.height + 0.0_f64.max(spare.min((hidden - 44.0) / 2.0)),
            0.0,
            self.height,
            self.height,
        )
    }

    pub fn full(&self) -> f64 {
        self.width / 1280.0
    }
    pub fn clock_top(&self) -> f64 {
        46.0
    }
    pub fn clock_low(&self) -> f64 {
        self.height - 264.0
    }
    pub fn label_top(&self) -> f64 {
        self.height - 202.0
    }
    pub fn title_top(&self) -> f64 {
        190.0 + (self.height - 720.0) / 2.0
    }

    pub fn place(&self, art: &ArtShape, scene: RoomScene, pan: f64) -> Place {
        let c = art.center;
        let room = art
            .title_box
            .map(|title| (0.0_f64).max((1276.0 - title.max_x()) / (title.max_x() - c.0).max(1.0)));
        let grow = room.map(|room| room.min(0.012)).unwrap_or(0.03);
        let stays = art.has_title() && art.edges.top;
        match scene {
            RoomScene::Cover => {
                let flat = self.height / 1280.0;
                let k = flat * (1.0 + grow);
                Place {
                    scale: k,
                    x: self.print(art).min_x() - c.0 * (k - flat),
                    y: if stays { 0.0 } else { -c.1 * (k - flat) },
                }
            }
            RoomScene::Collage => Place {
                scale: self.full() * (1.0 + grow),
                x: -c.0 * grow * self.full(),
                y: -pan - if stays { 0.0 } else { c.1 * grow * self.full() },
            },
            RoomScene::Words => {
                let k = ((if art.edges.right { 470.0 } else { 430.0 }) / art.box_.width)
                    .min(600.0 / art.box_.height)
                    .min(0.66);
                Place {
                    scale: k,
                    x: if art.edges.right {
                        self.width + 8.0 - 1280.0 * k
                    } else {
                        1048.0 + self.extra() - art.box_.mid_x() * k
                    },
                    y: if art.edges.bottom {
                        self.height + 8.0 - 1280.0 * k
                    } else {
                        self.height / 2.0 + 6.0 - art.box_.mid_y() * k
                    },
                }
            }
        }
    }

    pub fn range(&self, art: &ArtShape) -> (f64, f64, bool) {
        let end = 1280.0 * self.full() - self.height;
        let most = (end - 60.0 * self.full()).max(0.0);
        let hold = |v: f64, a: f64, b: f64| v.max(a).min(a.max(b));
        let chin = art.face.map(|face| face.max_y() + face.height * 0.2);
        let brow = art
            .face
            .map(|face| face.min_y() * 1.012 * self.full() - 10.0)
            .unwrap_or(f64::INFINITY);
        if art.has_title() {
            if let Some(title) = art.title_box {
                let start = hold((art.box_.min_y() - 40.0) * self.full(), 0.0, most);
                let goal = chin
                    .map(|chin| chin * 1.012 * self.full() + 50.0 - self.height)
                    .unwrap_or(
                        ((art.outline_top + (art.box_.max_y() - art.outline_top) * 0.55) * 1.012
                            * self.full()
                            + 50.0
                            - self.height)
                            .min(title.min_y() * self.full() - 16.0),
                    );
                return (start, hold(goal.min(brow), start, end), true);
            }
        }
        let mut middle = if art.has_cutout {
            hold((art.box_.min_y() - 40.0) * self.full(), 0.0, most) + 40.0
        } else {
            end / 2.0
        };
        let mut sway = 40.0;
        if let (Some(face), Some(chin)) = (art.face, chin) {
            let low = (chin * 1.03 * self.full() + 40.0 - self.height).max(0.0);
            let high = (face.min_y() * 1.03 * self.full() - 40.0).max(0.0);
            if low <= high {
                sway = 40.0_f64.min((high - low) / 2.0);
                middle = hold(middle, low + sway, high - sway);
            } else {
                sway = 0.0;
                middle = ((low + high) / 2.0).min(brow);
            }
        }
        middle = hold(middle, sway, end - sway);
        (middle - sway, middle + sway, false)
    }

    pub fn clock_is_low(&self, art: &ArtShape) -> bool {
        if art.has_title() && art.box_.min_y() < 110.0 {
            return true;
        }
        let Some(face) = art.face else {
            return false;
        };
        let (from, to, _) = self.range(art);
        face.min_x() * self.full() < 180.0
            && face.max_x() * self.full() > 62.0
            && face.min_y() * self.full() - to < self.clock_top() + 58.0
            && face.max_y() * self.full() - from > self.clock_top() - 10.0
    }

    pub fn pan(&self, art: &ArtShape, time: f64, since: f64) -> f64 {
        let (from, to, travels) = self.range(art);
        if !travels {
            return (from + to) / 2.0 + (to - from) / 2.0 * (time * 0.2).sin();
        }
        let ease = |k: f64| 0.5 - 0.5 * (std::f64::consts::PI * k.clamp(0.0, 1.0)).cos();
        let q = since.max(0.0).rem_euclid(25.0);
        from + (to - from) * (ease((q - 1.8) / 7.0) - ease((q - 15.0) / 7.0))
    }

    pub const FACE_REACHED: f64 = 8.8;
    pub const FACE_DONE: f64 = 15.0;

    pub fn pan_lead(art: &ArtShape, left: f64) -> f64 {
        if art.shows_face_later() && left < 12.0 {
            Self::FACE_REACHED
        } else {
            0.0
        }
    }
}
