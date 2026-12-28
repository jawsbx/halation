use crate::cover_store::{cache_name, CoverStore};
use crate::lyrics_finder::LyricsFinder;
use crate::other_covers::{AlbumKey, OtherCovers};
use crate::print::{self, Print};
use crate::settings::Settings;
use crate::sound::SoundTap;
use crate::text::Type;
use crate::Paths;
use halation_core::{
    EdgeLight, FakeSpotifyLink, LightColor, LightInput, LightLook, LightWhat, LyricSheet,
    LyricsReader, PlayState, RoomLayout, RoomScene, ScenePlan, SongClock, SoundFrame, SpotifyCommand,
    SpotifyLink, SpotifyState,
};
use image::{Rgba, RgbaImage};
use std::collections::HashMap;
use std::path::{Path, PathBuf};
use std::time::{SystemTime, UNIX_EPOCH};

pub struct Room {
    pub link: Box<dyn SpotifyLink>,
    pub fake: bool,
    clock: SongClock,
    light: EdgeLight,
    settings: Settings,
    state: SpotifyState,
    sheet: Option<LyricSheet>,
    plan: ScenePlan,
    choice: Option<RoomScene>,
    pub art_key: String,
    print: Option<Print>,
    print_size: (u32, u32),
    cover: Option<RgbaImage>,
    others: Vec<RgbaImage>,
    glow: i32,
    sound: Option<SoundTap>,
    paths: Paths,
    lyrics: HashMap<String, Vec<String>>,
    covers: PathBuf,
    pub controls: bool,
    pub tuning: bool,
    pub fullscreen: bool,
    pub display_name: String,
    touched: f64,
    pub setup: bool,
    typeface: Type,
    last: f64,
}

impl Room {
    pub fn open(fake: bool, settings: Settings) -> Self {
        let root = repo_root();
        let paths = Paths::system();
        let sound = if fake {
            None
        } else {
            let tap = SoundTap::new();
            tap.start();
            Some(tap)
        };
        let mut room = Self {
            link: if fake {
                let text = std::fs::read_to_string(root.join("Halation/Spotify/PretendSongs.json")).unwrap_or_else(|_| "[]".into());
                Box::new(TickingFake(FakeSpotifyLink::from_json(&text).unwrap_or_else(|_| FakeSpotifyLink::new(Vec::new()))))
            } else {
                crate::open_spotify()
            },
            fake,
            clock: SongClock::new(),
            light: EdgeLight::new(),
            setup: !settings.has_set_up() && !fake,
            settings,
            state: SpotifyState::Closed,
            sheet: None,
            plan: ScenePlan::new(None, 0.0),
            choice: None,
            art_key: String::new(),
            print: None,
            print_size: (0, 0),
            cover: None,
            others: Vec::new(),
            glow: 0xDFE5F5,
            sound,
            paths,
            lyrics: load_lyrics(&root),
            covers: root.join("Halation/Spotify/PretendCovers"),
            controls: false,
            tuning: false,
            fullscreen: true,
            display_name: "current".into(),
            touched: 0.0,
            typeface: Type::load(),
            last: now(),
        };
        room.link.start();
        room
    }

    pub fn tick(&mut self, width: u32, height: u32) -> Frame {
        let time = now();
        let passed = (time - self.last).clamp(0.0, 0.1);
        self.last = time;
        if let Some(reading) = self.link.take_reading() {
            if let SpotifyState::Item(item) = &reading {
                self.clock.read(item);
                if self.art_key != item.id {
                    self.load_song(item);
                }
            }
            self.state = reading;
        }
        let position = self.clock.position(time);
        let scene = self.choice.unwrap_or_else(|| self.plan.scene(position));
        let sound = if self.fake {
            SoundFrame::pretend(position)
        } else if let Some(tap) = &self.sound {
            tap.set_playing(playing_now(&self.state));
            tap.frame()
        } else {
            SoundFrame::default()
        };
        let playing = matches!(&self.state, SpotifyState::Item(item) if item.state == PlayState::Playing);
        let look = self.light.step(
            &LightInput {
                what: match &self.state {
                    SpotifyState::Item(item) => LightWhat::Song(item.id.clone()),
                    _ => LightWhat::Nothing,
                },
                position,
                length: self.clock.length,
                is_playing: playing,
                beat: sound.beat,
                mode: self.settings.light_mode(),
                color: Some(LightColor::from_hex(self.glow)),
                reduces_motion: false,
            },
            passed,
        );
        if time - self.touched > 3.0 && playing && !self.tuning {
            self.controls = false;
        }
        let layout = RoomLayout::new(width as f64, height as f64);
        if self.print.is_none() || self.print_size != (width, height) {
            self.rebuild_print(layout);
            self.print_size = (width, height);
        }
        let overlay = self.overlay(width, height, layout, scene, position);
        Frame {
            look,
            scene: match scene {
                RoomScene::Cover => 0.0,
                RoomScene::Words => 1.0,
                RoomScene::Collage => 2.0,
            },
            rest: if playing { 0.0 } else { 1.0 },
            overlay,
            picture: self.print.as_ref().map(|print| {
                if scene == RoomScene::Collage {
                    self.collage_picture(print.picture.width(), print.picture.height())
                } else {
                    print.picture.clone()
                }
            }),
            soft: self.print.as_ref().map(|print| print.soft.clone()),
        }
    }

    pub fn touch(&mut self) {
        self.touched = now();
        self.controls = true;
    }

    pub fn key_space(&mut self) {
        if let SpotifyState::Item(item) = &self.state {
            self.link.send(if item.state == PlayState::Playing {
                SpotifyCommand::Pause
            } else {
                SpotifyCommand::Play
            });
        }
        self.touch();
    }

    pub fn next(&mut self) {
        self.link.send(SpotifyCommand::Next);
        self.touch();
    }

    pub fn previous(&mut self) {
        self.link.send(SpotifyCommand::Previous);
        self.touch();
    }

    pub fn set_scene(&mut self, scene: Option<RoomScene>) {
        self.choice = scene;
        self.touch();
    }

    pub fn toggle_tune(&mut self) {
        self.tuning = !self.tuning;
        self.touch();
    }

    pub fn finish_setup(&mut self) {
        self.setup = false;
        self.settings.set_has_set_up(true);
    }

    pub fn cycle_light(&mut self) {
        let next = match self.settings.light_mode() {
            halation_core::LightMode::Lap => halation_core::LightMode::Drift,
            halation_core::LightMode::Drift => halation_core::LightMode::Still,
            halation_core::LightMode::Still => halation_core::LightMode::Lap,
        };
        self.settings.set_light_mode(next);
        self.touch();
    }

    pub fn cycle_lyrics(&mut self) {
        let next = match self.settings.lyric_style() {
            halation_core::LyricStyle::Rise => halation_core::LyricStyle::Pop,
            halation_core::LyricStyle::Pop => halation_core::LyricStyle::Sweep,
            halation_core::LyricStyle::Sweep => halation_core::LyricStyle::Rise,
        };
        self.settings.set_lyric_style(next);
        self.touch();
    }

    pub fn remember_display(&mut self, name: Option<String>) {
        self.settings.set_display_id(name);
        self.touch();
    }

    fn load_song(&mut self, item: &halation_core::NowPlaying) {
        self.art_key = item.id.clone();
        self.cover = item.cover_url.as_ref().and_then(|name| self.load_cover(name));
        self.others = self.load_others(item);
        self.glow = self
            .cover
            .as_ref()
            .map(|cover| {
                let pixels = crate::cover_store::pixels_from_rgba(cover, 64);
                halation_core::ColorPicker::pick(&pixels).glow
            })
            .unwrap_or(halation_core::ColorPicker::NO_COVER.glow);
        self.sheet = self.load_lyrics(item);
        self.plan = ScenePlan::new(self.sheet.as_ref(), item.length);
        self.print = None;
    }

    fn rebuild_print(&mut self, layout: RoomLayout) {
        self.print = Some(match &self.cover {
            Some(cover) => print::torn_print(layout, cover, self.glow),
            None => print::paper_print(layout),
        });
    }

    fn overlay(&self, width: u32, height: u32, layout: RoomLayout, scene: RoomScene, position: f64) -> RgbaImage {
        let mut canvas = RgbaImage::from_pixel(width.max(1), height.max(1), Rgba([0, 0, 0, 0]));
        let unit = layout.scale as f32;
        if self.setup {
            self.typeface.draw(&mut canvas, "Halation", 80.0 * unit, 180.0 * unit, 64.0 * unit, [255, 255, 255, 255]);
            let help = if cfg!(target_os = "macos") {
                "Allow Halation to read Spotify, then choose whether the light follows the beat."
            } else {
                "Open the Spotify desktop app. Halation reads it over MPRIS. If the beat cannot hear Spotify alone, it listens to the default output."
            };
            self.typeface.draw(&mut canvas, help, 80.0 * unit, 280.0 * unit, 22.0 * unit, [220, 220, 230, 255]);
            self.typeface.draw(&mut canvas, "Press Enter to start", 80.0 * unit, 340.0 * unit, 22.0 * unit, [255, 255, 255, 255]);
            return canvas;
        }
        match &self.state {
            SpotifyState::Item(item) => {
                let title_y = if scene == RoomScene::Words { 120.0 } else { layout.title_top() };
                let text_width = ((layout.tear() - 96.0 - 48.0) * layout.scale) as f32;
                let title_h = self.typeface.draw_wrapped(&mut canvas, &item.title, 96.0 * unit, title_y as f32 * unit, 56.0 * unit, text_width, [255, 255, 255, 255]);
                self.typeface.draw_wrapped(&mut canvas, &item.artist, 96.0 * unit, title_y as f32 * unit + title_h + 12.0 * unit, 24.0 * unit, text_width, [200, 206, 220, 255]);
                if scene == RoomScene::Words {
                    if let Some(sheet) = &self.sheet {
                        let lines = sheet.lines(position, self.settings.lyric_style(), false);
                        for (i, line) in lines.iter().enumerate() {
                            let text = line.phrase.text();
                            let alpha = (line.opacity * 255.0) as u8;
                            self.typeface.draw_wrapped(
                                &mut canvas,
                                &text,
                                96.0 * unit,
                                (360.0 + i as f64 * 48.0 + line.up * 20.0) as f32 * unit,
                                28.0 * unit,
                                text_width,
                                [255, 255, 255, alpha],
                            );
                        }
                    } else {
                        self.typeface.draw(&mut canvas, "No synced lyrics for this one.", 96.0 * unit, 400.0 * unit, 22.0 * unit, [200, 206, 220, 220]);
                    }
                }
            }
            SpotifyState::Missing => self.message(&mut canvas, unit, "Spotify isn’t installed", "Install the Spotify desktop app, then come back."),
            SpotifyState::Closed => self.message(&mut canvas, unit, "Spotify isn’t open", "Open Spotify and play something."),
            SpotifyState::Nothing => self.message(&mut canvas, unit, "Nothing is playing", "Play something in Spotify."),
            SpotifyState::Refused | SpotifyState::NotAsked | SpotifyState::Asking => {
                self.message(&mut canvas, unit, "Halation can’t see Spotify yet", "Allow Halation to read the current song.")
            }
        }
        if self.controls || self.tuning {
            self.typeface.draw(&mut canvas, "Previous   Play   Next   Tune", 72.0 * unit, (layout.height as f32 - 64.0) * unit, 20.0 * unit, [255, 255, 255, 230]);
        }
        if self.tuning {
            let lines = [
                format!("Scene  {}", self.choice.map(|scene| scene.raw()).unwrap_or("Auto")),
                format!("Light  {:?}", self.settings.light_mode()),
                format!("Lyrics  {:?}", self.settings.lyric_style()),
                format!("Glow  {:.2}", self.settings.glow()),
                format!("Display  {}", self.display_name),
                if self.fullscreen { "Show as  Full screen".into() } else { "Show as  Window".into() },
                "1 Cover  2 Words  3 Collage  0 Auto   L light  Y lyrics  D display  W window".into(),
            ];
            for (i, line) in lines.iter().enumerate() {
                self.typeface.draw(&mut canvas, line, 72.0 * unit, (80.0 + i as f32 * 28.0) * unit, 18.0 * unit, [255, 255, 255, 240]);
            }
        }
        canvas
    }

    fn load_cover(&self, name: &str) -> Option<RgbaImage> {
        if name.starts_with("http://") || name.starts_with("https://") {
            let store = CoverStore::new(self.paths.covers_dir());
            store.load(name, 1).ok()?;
            let file = self.paths.covers_dir().join(cache_name(name)).join("cover");
            return image::open(file).ok().map(|image| image.to_rgba8());
        }
        let path = self.covers.join(format!("{name}.jpg"));
        image::open(path).ok().map(|image| image.to_rgba8())
    }

    fn load_lyrics(&self, item: &halation_core::NowPlaying) -> Option<LyricSheet> {
        if let Some(choices) = self.lyrics.get(&item.id) {
            let lines = LyricsReader::lyricsfile(choices.first()?);
            return LyricSheet::from_lines(&lines, item.length);
        }
        if self.fake || !self.settings.looks_up_lyrics() {
            return None;
        }
        let mut finder = LyricsFinder::new(self.paths.lyrics_dir());
        let found = finder
            .find(&halation_core::LyricSong {
                id: item.id.clone(),
                title: item.title.clone(),
                artist: item.artist.clone(),
                album: item.album.clone(),
                length: item.length,
            })
            .ok()?;
        let text = found.choices.first()?.text.as_str();
        let lines = LyricsReader::lyricsfile(text);
        LyricSheet::from_lines(&lines, item.length)
    }

    fn load_others(&self, item: &halation_core::NowPlaying) -> Vec<RgbaImage> {
        if self.fake || !self.settings.shows_other_covers() {
            return Vec::new();
        }
        let Some(cover) = &self.cover else { return Vec::new() };
        let pixels = crate::cover_store::pixels_from_rgba(cover, 64);
        let ratio = cover.width() as f64 / cover.height().max(1) as f64;
        let mut finder = OtherCovers::new(self.paths.albums_dir());
        let urls = finder.find(
            &AlbumKey {
                artist: item.album_artist.clone(),
                title: item.album.clone(),
            },
            &pixels,
            ratio,
        );
        urls.into_iter().filter_map(|url| self.load_cover(&url)).collect()
    }

    fn collage_picture(&self, width: u32, height: u32) -> RgbaImage {
        let mut pictures = Vec::new();
        if let Some(cover) = &self.cover {
            pictures.push(cover);
        }
        pictures.extend(self.others.iter());
        if pictures.is_empty() {
            return print::paper_print(RoomLayout::new(width as f64, height as f64)).picture;
        }
        let mut out = RgbaImage::new(width.max(1), height.max(1));
        let columns = pictures.len().min(3) as u32;
        let cell = (width / columns).max(1);
        for (i, cover) in pictures.iter().take(columns as usize).enumerate() {
            let tile = print::collage(cover, cell, height.max(1));
            image::imageops::overlay(&mut out, &tile, (i as u32 * cell) as i64, 0);
        }
        out
    }

    fn message(&self, canvas: &mut RgbaImage, unit: f32, title: &str, help: &str) {
        self.typeface.draw(canvas, title, 80.0 * unit, 240.0 * unit, 40.0 * unit, [255, 255, 255, 255]);
        self.typeface.draw(canvas, help, 80.0 * unit, 310.0 * unit, 22.0 * unit, [210, 214, 224, 255]);
    }
}

pub struct Frame {
    pub look: LightLook,
    pub scene: f32,
    pub rest: f32,
    pub overlay: RgbaImage,
    pub picture: Option<RgbaImage>,
    pub soft: Option<RgbaImage>,
}

struct TickingFake(FakeSpotifyLink);

impl SpotifyLink for TickingFake {
    fn start(&mut self) {
        self.0.start();
    }
    fn stop(&mut self) {
        self.0.stop();
    }
    fn ask_permission(&mut self) {
        self.0.ask_permission();
    }
    fn send(&mut self, command: SpotifyCommand) {
        self.0.send(command);
    }
    fn take_reading(&mut self) -> Option<SpotifyState> {
        self.0.publish();
        self.0.take_reading()
    }
}

fn playing_now(state: &SpotifyState) -> bool {
    matches!(state, SpotifyState::Item(item) if item.state == PlayState::Playing)
}

fn now() -> f64 {
    SystemTime::now().duration_since(UNIX_EPOCH).map(|d| d.as_secs_f64()).unwrap_or(0.0)
}

fn repo_root() -> PathBuf {
    Path::new(env!("CARGO_MANIFEST_DIR")).join("../../..")
}

fn load_lyrics(root: &Path) -> HashMap<String, Vec<String>> {
    let path = root.join("Halation/Spotify/PretendLyrics.json");
    std::fs::read_to_string(path)
        .ok()
        .and_then(|text| serde_json::from_str(&text).ok())
        .unwrap_or_default()
}
