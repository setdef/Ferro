// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! Test hooks that read a String's or an Array's length the ways magnus
//! does, so the tests check the reads the gem's copy of magnus patches
//! (`docs/contributors/design/repository.md`, "magnus and rb-sys on Ruby
//! 4.1"). Every gem carries the same copy, so these check it for all of
//! them, from this gem because its tests already build with hooks and open
//! no desktop. Only a build with the `test-hooks` feature has them
//! (`Cargo.toml`).

use ferro_magnus_dylib::magnus;
use magnus::{Error, RArray, RString, Ruby};

/// The length magnus's `RString::len` reads.
pub fn string_len(string: RString) -> usize {
    string.len()
}

/// The bytes `RString::to_bytes` copies, a slice as long as the length
/// magnus's `RString::as_slice` reads, as a new String.
pub fn string_bytes(ruby: &Ruby, string: RString) -> RString {
    ruby.str_from_slice(&string.to_bytes())
}

/// The length magnus's `RArray::len` reads.
pub fn array_len(array: RArray) -> usize {
    array.len()
}

/// The Integers `RArray::to_vec` converts, a slice as long as the length
/// magnus's `RArray::as_slice` reads.
pub fn array_values(array: RArray) -> Result<Vec<i64>, Error> {
    array.to_vec()
}
