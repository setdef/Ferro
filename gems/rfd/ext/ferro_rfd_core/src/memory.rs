// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! The length check of the extension's `memory.rs`, which copies between
//! Ruby's memory and Rust's (`gems/rfd/docs/contributors/design.md`, "Running
//! out of memory").

/// Whether Ruby's String functions take `len` bytes, as `make` (one of them)
/// declares its length.
///
/// That is a `long` before Ruby 4.1, which is 32 bits on Windows, and
/// `rb_len_t` from Ruby 4.1 on. magnus casts a longer length with `as`, which
/// would keep only its low bits.
pub fn fits<L: TryFrom<usize>, V>(
    _make: unsafe extern "C" fn(*const std::ffi::c_char, L) -> V,
    len: usize,
) -> bool {
    L::try_from(len).is_ok()
}

#[cfg(test)]
mod tests {
    use super::fits;

    extern "C" fn long_length(_: *const std::ffi::c_char, _: i32) -> usize {
        0
    }

    extern "C" fn wide_length(_: *const std::ffi::c_char, _: i64) -> usize {
        0
    }

    /// A 32-bit length, as Ruby 4.0's `long` on Windows, takes `2**31 - 1`
    /// bytes and no more; a 64-bit one takes that and more.
    #[test]
    fn a_length_fits_the_type_ruby_declares() {
        assert!(fits(long_length, (1 << 31) - 1));
        assert!(!fits(long_length, 1 << 31));
        assert!(fits(wide_length, 1 << 31));
    }
}
