// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The Rust of ferro-arboard's native layer that calls nothing in Ruby,
//! which arboard's library links, and whose tests build a test binary that
//! needs no Ruby (`gems/arboard/docs/contributors/design.md`, "The crates").

#[cfg(all(
    unix,
    not(any(target_os = "macos", target_os = "android", target_os = "emscripten"))
))]
pub mod background_drop;
pub mod deadline;
pub mod failure;
pub mod gvl;
pub mod images;
pub mod lengths;
pub mod lock;
pub mod settings;
#[cfg(all(
    unix,
    not(any(target_os = "macos", target_os = "android", target_os = "emscripten"))
))]
pub mod wait_thread;

/// The features of the gem's `[features]` table (the extension's
/// `Cargo.toml`), `test-hooks` aside since no installer chooses it, which
/// `Ferro::Arboard::FEATURES` lists where the build has them.
pub const FEATURES: [&str; 1] = ["wayland-data-control"];

#[cfg(test)]
mod tests {
    use crate::failure::panic_message;
    use std::panic::{self, AssertUnwindSafe};

    /// The message `operation` panics with, or `None` if it returns.
    pub fn panic_text<T>(operation: impl FnOnce() -> T) -> Option<String> {
        panic::catch_unwind(AssertUnwindSafe(operation))
            .err()
            .map(|payload| panic_message(payload.as_ref()))
    }

    /// `FEATURES` names exactly the features of the `[features]` table in
    /// the crate's `Cargo.toml`, `test-hooks` aside, so a feature added
    /// there cannot be missing from `Ferro::Arboard::FEATURES`.
    #[test]
    fn features_name_the_cargo_feature_table() {
        let manifest = include_str!("../../ferro_arboard/Cargo.toml");
        let table: Vec<&str> = manifest
            .lines()
            .skip_while(|line| line.trim() != "[features]")
            .skip(1)
            .take_while(|line| !line.starts_with('['))
            .filter(|line| !line.starts_with('#'))
            .filter_map(|line| line.split_once('=').map(|(name, _)| name.trim()))
            .filter(|name| *name != "test-hooks")
            .collect();
        let names: Vec<&str> = super::FEATURES.to_vec();
        assert_eq!(names, table);
    }
}
