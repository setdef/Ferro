// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Unicode-3.0

//! tinystr as a Rust shared library, the one that every Ferro gem's
//! extension in a process uses
//! (`gems/tinystr/docs/contributors/design.md`).

pub use tinystr;

// tinystr implements zerovec's traits for its types. rustc takes a crate from
// its shared library only where the code refers to the library's crate, and
// would otherwise build zerovec into this one.
use ferro_zerovec_dylib as _;
