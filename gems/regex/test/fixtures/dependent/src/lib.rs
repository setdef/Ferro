// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The extension `test/test_sharing.rb` builds. Ruby calls `Init_dependent`
//! when it loads it, which defines `FerroRegexDependent` with magnus's code
//! and compiles a regular expression with regex's, so the extension imports
//! both from the shared libraries by name. magnus's library depends on
//! rb-sys's, so Ruby finds `ruby_abi_version` through this extension on
//! Linux too (gems/rb_sys/docs/contributors/design.md, "A gem that uses
//! ferro-rb_sys").

// rustc links a crate only where the code names it, so naming the dylib
// crates is what makes rustc take rb-sys, bytes, magnus, memchr, and regex
// from the shared libraries.
use ferro_bytes_dylib as _;
use ferro_magnus_dylib as _;
use ferro_memchr_dylib as _;
use ferro_rb_sys_dylib as _;
use ferro_regex_dylib as _;
use magnus::{prelude::*, Error, Ruby};
use regex::Regex;

/// The digits that a regular expression for digits finds in "abc 123", by
/// regex's code, from where memchr finds the first of them. memchr is in
/// ferro-memchr's library, so the extension gets it from there.
fn found(ruby: &Ruby) -> Result<String, Error> {
    let digits = Regex::new(r"\d+")
        .map_err(|error| Error::new(ruby.exception_runtime_error(), error.to_string()))?;
    let haystack = "abc 123";
    Ok(digits
        .find_at(haystack, memchr::memchr(b'1', haystack.as_bytes()).unwrap_or(0))
        .map_or_else(String::new, |found| found.as_str().to_owned()))
}

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    ruby.define_module("FerroRegexDependent")?
        .const_set("FOUND", found(ruby)?)?;
    Ok(())
}
