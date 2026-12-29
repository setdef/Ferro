// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The native half of ferro-futures_io, which builds on Linux and macOS alone.
//!
//! rustc links this extension with `futures-io`'s shared library,
//! `ferro_futures_io_dylib`, and with the shared libraries of magnus, bytes,
//! rb-sys, and Rust's standard library, so the system's loader loads
//! `futures-io`'s library, from beside the extension, when Ruby loads it.
//! Every other Ferro gem whose extension rustc linked the same way then
//! finds the library already loaded, by its name, and uses this copy
//! (`gems/futures_io/docs/contributors/design.md`).
//!
//! The extension defines `Ferro::FuturesIo::Native`, a private module, and
//! nothing in it yet: the gem's items are still to be bound. It reaches
//! Ruby through magnus.
use std::hint::black_box;
use std::io;
use std::pin::Pin;
use std::task::{Context, Poll};

use ferro_futures_io_dylib::futures_io::AsyncRead;
use ferro_magnus_dylib::magnus::{self, Error, Module, Ruby};

/// `AsyncRead::poll_read` of a byte slice.
type PollRead = fn(Pin<&mut &'static [u8]>, &mut Context<'_>, &mut [u8]) -> Poll<io::Result<usize>>;

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    // The linker makes the extension depend on a library only where the
    // extension refers to one of its symbols: rustc links with --as-needed on
    // Linux. futures-io's items are traits, mostly with generic
    // implementations, compiled where they are used. The extension refers to
    // the poll_read of its implementation for &[u8] (futures-io 0.3.34,
    // src/lib.rs:373), which is neither generic over a type nor marked inline
    // and so is compiled into the library, so that loading the extension loads
    // the library.
    black_box(<&'static [u8] as AsyncRead>::poll_read as PollRead);
    ruby.define_module("Ferro")?
        .define_module("FuturesIo")?
        .define_module("Native")?;
    Ok(())
}
