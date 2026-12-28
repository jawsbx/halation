use crate::print::{fibre, grain};
use crate::renderer::Gpu;
use crate::room::Room;
use crate::settings::Settings;
use crate::Paths;
use halation_core::RoomScene;
use std::sync::Arc;
use winit::event::{ElementState, Event, MouseButton, WindowEvent};
use winit::event_loop::{ControlFlow, EventLoop};
use winit::keyboard::{Key, NamedKey};
use winit::window::{Fullscreen, WindowBuilder};

pub fn run(fake: bool) {
    let event_loop = EventLoop::new().expect("window");
    let window = Arc::new(
        WindowBuilder::new()
            .with_title("Halation")
            .with_inner_size(winit::dpi::LogicalSize::new(1280.0, 720.0))
            .build(&event_loop)
            .expect("window"),
    );
    let settings = Settings::load(&Paths::system());
    let monitors: Vec<_> = event_loop.available_monitors().collect();
    let mut display = pick_display(settings.display_id(), &monitors);
    if let Some(monitor) = display.and_then(|index| monitors.get(index).cloned()) {
        window.set_fullscreen(Some(Fullscreen::Borderless(Some(monitor))));
    } else {
        window.set_fullscreen(Some(Fullscreen::Borderless(None)));
    }
    let mut gpu = pollster::block_on(Gpu::new(Arc::clone(&window)));
    let mut room = Room::open(fake, settings);
    room.display_name = display
        .and_then(|index| monitors.get(index))
        .and_then(|monitor| monitor.name())
        .unwrap_or_else(|| "current".into());
    let fibre = fibre(512);
    let grain = grain(320);
    let mut art_key = String::new();

    event_loop
        .run(move |event, target| {
            target.set_control_flow(ControlFlow::Poll);
            match event {
                Event::WindowEvent { event, .. } => match event {
                    WindowEvent::CloseRequested => target.exit(),
                    WindowEvent::Resized(size) => gpu.resize(size.width, size.height),
                    WindowEvent::CursorMoved { position, .. } => room.pointer(position.x, position.y),
                    WindowEvent::MouseInput { state: ElementState::Pressed, button: MouseButton::Left, .. } => {
                        let size = window.inner_size();
                        match room.click(size.width.max(1), size.height.max(1)) {
                            Some(crate::room::UiAction::Display) => {
                                if !monitors.is_empty() {
                                    let next = display.map(|index| (index + 1) % monitors.len()).unwrap_or(0);
                                    display = Some(next);
                                    let monitor = monitors[next].clone();
                                    room.display_name = monitor.name().unwrap_or_else(|| format!("Display {}", next + 1));
                                    room.remember_display(monitor.name());
                                    if room.fullscreen {
                                        window.set_fullscreen(Some(Fullscreen::Borderless(Some(monitor))));
                                    }
                                }
                            }
                            Some(crate::room::UiAction::ShowAs) => {
                                room.fullscreen = !room.fullscreen;
                                if room.fullscreen {
                                    let monitor = display.and_then(|index| monitors.get(index).cloned());
                                    window.set_fullscreen(Some(Fullscreen::Borderless(monitor)));
                                } else {
                                    window.set_fullscreen(None);
                                }
                            }
                            _ => {}
                        }
                    }
                    WindowEvent::KeyboardInput { event, .. } if event.state == ElementState::Pressed => {
                        match event.logical_key.as_ref() {
                            Key::Named(NamedKey::Escape) => {
                                if room.tuning {
                                    room.tuning = false;
                                } else if room.fullscreen {
                                    room.fullscreen = false;
                                    window.set_fullscreen(None);
                                }
                            }
                            Key::Named(NamedKey::Space) => room.key_space(),
                            Key::Named(NamedKey::ArrowRight) => room.next(),
                            Key::Named(NamedKey::ArrowLeft) => room.previous(),
                            Key::Named(NamedKey::Enter) => room.finish_setup(),
                            Key::Character("t") | Key::Character("T") => room.toggle_tune(),
                            Key::Character("0") => room.set_scene(None),
                            Key::Character("1") => room.set_scene(Some(RoomScene::Cover)),
                            Key::Character("2") => room.set_scene(Some(RoomScene::Words)),
                            Key::Character("3") => room.set_scene(Some(RoomScene::Collage)),
                            Key::Character("l") | Key::Character("L") if room.tuning => room.cycle_light(),
                            Key::Character("y") | Key::Character("Y") if room.tuning => room.cycle_lyrics(),
                            Key::Character("d") | Key::Character("D") if room.tuning => {
                                if !monitors.is_empty() {
                                    let next = display.map(|index| (index + 1) % monitors.len()).unwrap_or(0);
                                    display = Some(next);
                                    let monitor = monitors[next].clone();
                                    room.display_name = monitor.name().unwrap_or_else(|| format!("Display {}", next + 1));
                                    room.remember_display(monitor.name());
                                    if room.fullscreen {
                                        window.set_fullscreen(Some(Fullscreen::Borderless(Some(monitor))));
                                    }
                                }
                            }
                            Key::Character("w") | Key::Character("W") if room.tuning => {
                                room.fullscreen = !room.fullscreen;
                                if room.fullscreen {
                                    let monitor = display.and_then(|index| monitors.get(index).cloned());
                                    window.set_fullscreen(Some(Fullscreen::Borderless(monitor)));
                                } else {
                                    window.set_fullscreen(None);
                                }
                                room.touch();
                            }
                            _ => {}
                        }
                    }
                    WindowEvent::RedrawRequested => {
                        let size = window.inner_size();
                        let frame = room.tick(size.width.max(1), size.height.max(1));
                        if let (Some(picture), Some(soft)) = (frame.picture, frame.soft) {
                            let key = format!("{}:{:.0}:{}x{}", room.art_key, frame.scene, picture.width(), picture.height());
                            if art_key != key {
                                gpu.upload_art(&picture, &soft, &fibre, &grain);
                                art_key = key;
                            }
                        }
                        gpu.draw(frame.look, frame.scene, frame.rest, &frame.overlay);
                    }
                    _ => {}
                },
                Event::AboutToWait => window.request_redraw(),
                _ => {}
            }
        })
        .expect("event loop");
}

fn pick_display(saved: Option<&str>, monitors: &[winit::monitor::MonitorHandle]) -> Option<usize> {
    if monitors.is_empty() {
        return None;
    }
    if let Some(saved) = saved {
        if let Some(index) = monitors.iter().position(|monitor| monitor.name().as_deref() == Some(saved)) {
            return Some(index);
        }
    }
    monitors
        .iter()
        .position(|monitor| monitor.name().is_some_and(|name| name.to_lowercase().contains("sceptre")))
        .or(Some(0))
}
