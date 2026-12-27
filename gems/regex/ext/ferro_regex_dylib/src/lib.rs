// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! `regex` as a Rust shared library, the one that every Ferro gem's
//! extension in a process uses (`gems/regex/docs/contributors/design.md`).

// rustc links a crate only where the code names it, so naming ferro-memchr's
// library crate is what makes rustc take memchr from that shared library.
use ferro_memchr_dylib as _;

pub use regex;
