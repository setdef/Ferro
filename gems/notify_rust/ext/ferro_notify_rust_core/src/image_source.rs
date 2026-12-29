// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! What the gem reads from the text of the image crate's error that an
//! `ImageError::CantOpen` holds (the extension's `linux.rs`, `held_source`).

/// The OS error code that an `io::Error`'s `Display` text ends with,
/// `(os error N)`.
#[must_use]
pub fn os_code(text: &str) -> Option<i32> {
    text.strip_suffix(')')?
        .rsplit_once("(os error ")?
        .1
        .parse()
        .ok()
}

#[cfg(test)]
mod tests {
    use super::os_code;

    /// `io::Error`'s `Display` ends an OS error with `(os error N)`.
    #[test]
    fn the_os_code_is_read_from_ios_display_text() {
        let text = std::io::Error::from_raw_os_error(2).to_string();
        assert_eq!(os_code(&text), Some(2));
        assert_eq!(os_code("custom"), None);
        assert_eq!(os_code("odd (os error x)"), None);
    }
}
