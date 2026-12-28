fn main() {
    let fake = std::env::args().any(|arg| arg == "--fake")
        || std::env::var("HALATION_FAKE").ok().as_deref() == Some("1");
    halation_app::run(fake);
}
