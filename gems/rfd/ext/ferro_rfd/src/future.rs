// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! The class of the native future that a `Ferro::Rfd::Future` holds, and its
//! methods (`gems/rfd/docs/contributors/design.md`, "Futures"). The
//! library wraps the future and waits for it.

use ferro_rfd_dylib::future::outcome_to_ruby;
use ferro_rfd_dylib::Future;
use magnus::{method, prelude::*, Error, RArray, RModule, Ruby};

/// `Native::Future#native_value` (private): waits for rfd's future and
/// returns its tagged output, and returns the same output on every
/// later call, to any thread. A panic is kept as `[:raise,
/// Ferro::Rfd::Error]`. A thread that calls this while another waits
/// waits too, and gets the same output.
///
/// Ruby checks for interrupts as this method returns (`vm_pop_frame`,
/// `vm_insnhelper.c:452` at Ruby v4.0.9, from
/// `vm_call_cfunc_with_frame_`, `:3914`), so an interrupt may also
/// discard the Array before Ruby stores it. The output stays in the future,
/// and the next call builds the Array again.
fn native_value(ruby: &Ruby, rb_self: &Future) -> Result<RArray, Error> {
    let outcome = rb_self.wait(ruby)?;
    outcome_to_ruby(ruby, &outcome)
}

/// `Native::Future#native_wait` (private): waits as `native_value` does, and
/// answers `nil`. The library reads what rfd's future finished with from the
/// future (`values.rs` there), so no Ruby object is made of it.
fn native_wait(ruby: &Ruby, rb_self: &Future) -> Result<(), Error> {
    rb_self.wait(ruby).map(drop)
}

/// Defines `Ferro::Rfd::Native::Future` under `native`.
pub fn define(ruby: &Ruby, native: RModule) -> Result<(), Error> {
    let class = native.define_class("Future", ruby.class_object())?;
    class.undef_default_alloc_func();
    // Resolve magnus's lazy class lookup now, on the main Ractor, as
    // ferro-arboard does: two Ractors making their first future at once
    // would otherwise race to fill it. The lookup is a static of the
    // library's, so this resolves it for every gem.
    let _ = <Future as magnus::TypedData>::class(ruby);
    class.define_private_method("native_value", method!(native_value, 0))?;
    class.define_private_method("native_wait", method!(native_wait, 0))?;
    Ok(())
}
