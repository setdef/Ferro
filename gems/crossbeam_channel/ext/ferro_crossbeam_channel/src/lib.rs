// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The native half of ferro-crossbeam_channel.
//!
//! rustc links this extension with `crossbeam-channel`'s shared library,
//! `ferro_crossbeam_channel_dylib`, and with the shared libraries of magnus, bytes,
//! rb-sys, and Rust's standard library, so the system's loader loads
//! `crossbeam-channel`'s library, from beside the extension, when Ruby loads it. Every
//! other Ferro gem whose extension rustc linked the same way then finds the
//! library already loaded, by its name, and uses this copy
//! (`gems/crossbeam_channel/docs/contributors/design.md`).
//!
//! The extension defines `Ferro::CrossbeamChannel::Native`, a private module, and
//! nothing in it yet: the gem's items are still to be bound. It reaches Ruby
//! through magnus.

use std::hint::black_box;
use std::time::{Duration, Instant};

use ferro_crossbeam_channel_dylib::crossbeam_channel::{self, Receiver};
use ferro_magnus_dylib::magnus::{self, Error, Module, Ruby};

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    // The linker makes the extension depend on a library only where the
    // extension refers to one of its symbols: rustc links with
    // --as-needed on Linux, and a Windows DLL imports only what it refers
    // to.
    // Most of crossbeam-channel is generic over what a channel carries, and is
    // compiled where it is used. The extension refers to after
    // (crossbeam-channel 0.5.17, src/channel.rs), which is neither generic nor
    // marked inline and so is compiled into the library, so that loading the
    // extension loads the library.
    black_box(crossbeam_channel::after as fn(Duration) -> Receiver<Instant>);
    ruby.define_module("Ferro")?
        .define_module("CrossbeamChannel")?
        .define_module("Native")?;
    Ok(())
}
