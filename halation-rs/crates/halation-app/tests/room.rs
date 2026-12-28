use halation_app::print_for_tests::{paper_print, torn_print};
use halation_core::RoomLayout;
use image::{Rgba, RgbaImage};

#[test]
fn shaders_are_the_ported_metal_sources() {
    let light = include_str!("../src/shaders/light.wgsl");
    let room = include_str!("../src/shaders/room.wgsl");
    assert!(light.contains("fn light"));
    assert!(light.contains("fn measure"));
    assert!(room.contains("fn room_pass"));
    assert!(room.contains("has_cut"));
}

#[test]
fn torn_print_keeps_the_cover_on_the_right() {
    let layout = RoomLayout::new(1280.0, 720.0);
    let cover = RgbaImage::from_pixel(64, 64, Rgba([200, 40, 40, 255]));
    let print = torn_print(layout, &cover, 0xC82828);
    let right = print.picture.get_pixel(1200, 360);
    let left = print.picture.get_pixel(40, 360);
    assert!(right[0] > 150, "cover shows on the torn print");
    assert_eq!(left[3], 0, "left of the tear stays clear for the title");
}

#[test]
fn file_cover_urls_decode_to_a_local_path() {
    let path = halation_app::http::file_path("file:///tmp/cover%20art.jpg").expect("file url");
    assert_eq!(path, std::path::PathBuf::from("/tmp/cover art.jpg"));
}

#[test]
fn paper_fallback_is_cream() {
    let print = paper_print(RoomLayout::new(1280.0, 720.0));
    let pixel = print.picture.get_pixel(1100, 200);
    assert!(pixel[0] > 180 && pixel[1] > 170);
}
