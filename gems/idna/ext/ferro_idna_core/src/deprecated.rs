// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! What the extension's bindings of idna's deprecated `Config` and `Idna`
//! need that calls nothing in Ruby (idna 1.1.0 `src/deprecated.rs`).
//!
//! The crate marks both types `#[deprecated]`, and binding them is the
//! point, so this module allows the lint.
#![allow(deprecated)]

use idna::Config;

/// A `Config`'s flags.
///
/// They are in the order its fields are declared
/// (`src/deprecated.rs:135-140`): `use_std3_ascii_rules`,
/// `transitional_processing`, `verify_dns_length`, `check_hyphens`.
pub type Flags = (bool, bool, bool, bool);

/// The `Config` with `flags`, built from `Config::default()` through its
/// setters (`src/deprecated.rs:143-201`).
pub fn config(flags: Flags) -> Config {
    let (std3, transitional, dns_length, hyphens) = flags;
    Config::default()
        .use_std3_ascii_rules(std3)
        .transitional_processing(transitional)
        .verify_dns_length(dns_length)
        .check_hyphens(hyphens)
}

// SPDX-SnippetBegin
// SPDX-SnippetCopyrightText: 2013-2025 The rust-url developers
// SPDX-License-Identifier: MIT OR Apache-2.0
// SPDX-SnippetComment: the assertion of idna 1.1.0's
//   Config::use_idna_2008_rules (src/deprecated.rs:204-214)

/// What `Config::use_idna_2008_rules` asserts (`src/deprecated.rs:212`).
pub const IDNA_2008: &str = "IDNA 2008 rules are no longer supported";

// SPDX-SnippetEnd

#[cfg(test)]
mod tests {
    use super::{config, IDNA_2008};
    use idna::Config;

    #[test]
    fn the_refusal_is_idnas_own_panic() {
        let payload = std::panic::catch_unwind(|| Config::default().use_idna_2008_rules(true))
            .err()
            .expect("idna panics");
        assert_eq!(crate::panic_of(&payload).0, IDNA_2008);
    }

    #[test]
    fn flags_reach_the_config() {
        assert_eq!(
            config((false, false, false, false))
                .to_ascii("a_b.com")
                .ok(),
            Some("a_b.com".to_owned())
        );
        assert!(config((true, false, false, false))
            .to_ascii("a_b.com")
            .is_err());
        assert_eq!(
            config((false, true, false, false)).to_ascii("faß.de").ok(),
            Some("fass.de".to_owned())
        );
        assert!(config((false, false, true, false))
            .to_ascii("a..b")
            .is_err());
        assert!(config((false, false, false, true))
            .to_ascii("-a.com")
            .is_err());
    }
}
