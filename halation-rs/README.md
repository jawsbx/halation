# Halation (Rust)

Cargo workspace for the cross-platform Halation app. The Swift Mac app stays in [`../Halation/`](../Halation/).

## Layout

| Crate | Role |
| --- | --- |
| [`crates/halation-core`](crates/halation-core/) | Portable types and logic |
| [`crates/halation-app`](crates/halation-app/) | Window, renderer, HTTP, settings, and OS adapters |

This is the workspace scaffold. Portable core, platform adapters, and the room renderer land in later steps.

## Check the workspace

```bash
cd halation-rs
cargo test
cargo run -p halation-app
```
