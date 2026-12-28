//! Portable Halation types and logic.
//!
//! This crate is a workspace placeholder. Song clock, lyrics, scenes, colour,
//! and beat math land in a later step.

/// Crate identity used by the app binary during scaffolding.
pub fn crate_name() -> &'static str {
    "halation-core"
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn crate_name_is_halation_core() {
        assert_eq!(crate_name(), "halation-core");
    }
}
