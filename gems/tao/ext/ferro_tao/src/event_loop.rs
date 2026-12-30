// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0

//! The classes of the native event loop and its target, which a Ruby
//! `EventLoop` and `EventLoopWindowTarget` hold, and their methods. The library
//! wraps tao's values and runs the loop (`ferro_tao_dylib`'s `event_loop.rs`).

use ferro_tao_dylib::{NativeEventLoop, NativeWindowTarget};
use magnus::{block::Proc, prelude::*, Error, RModule, Ruby, Value};

/// `Native.event_loop_new`: tao's `EventLoop::new`.
fn event_loop_new(ruby: &Ruby) -> Result<NativeEventLoop, Error> {
    NativeEventLoop::new(ruby)
}

/// `Native::EventLoop#window_target`: the target the loop derefs to.
fn window_target(ruby: &Ruby, rb_self: &NativeEventLoop) -> Result<NativeWindowTarget, Error> {
    rb_self.window_target(ruby)
}

/// `Native.run_return`: runs the loop that `event_loop`, a Ruby `EventLoop`,
/// holds, with `block`, and answers the exit code.
fn run_return(ruby: &Ruby, event_loop: Value, block: Proc) -> Result<i32, Error> {
    NativeEventLoop::run_return_block(ruby, event_loop, block)
}

/// `Native.run`: runs the loop that `event_loop` holds, with `block`, uses it
/// up, and raises the `SystemExit` that ends the process.
fn run(ruby: &Ruby, event_loop: Value, block: Proc) -> Result<(), Error> {
    NativeEventLoop::run_block(ruby, event_loop, block).map(|never| match never {})
}

/// `Native::EventLoop#debug`: tao's `Debug` text.
fn debug(ruby: &Ruby, rb_self: &NativeEventLoop) -> Result<String, Error> {
    rb_self.debug(ruby)
}

/// `Native::EventLoopWindowTarget#debug`: tao's `Debug` text.
fn target_debug(ruby: &Ruby, rb_self: &NativeWindowTarget) -> Result<String, Error> {
    rb_self.debug(ruby)
}

/// Defines the native classes and functions of the event loop.
pub fn define(ruby: &Ruby, native: RModule) -> Result<(), Error> {
    native.define_singleton_method("event_loop_new", magnus::function!(event_loop_new, 0))?;
    native.define_singleton_method("run_return", magnus::function!(run_return, 2))?;
    native.define_singleton_method("run", magnus::function!(run, 2))?;
    let event_loop = native.define_class("EventLoop", ruby.class_object())?;
    event_loop.undef_default_alloc_func();
    event_loop.define_method("window_target", magnus::method!(window_target, 0))?;
    event_loop.define_method("debug", magnus::method!(debug, 0))?;
    let target = native.define_class("EventLoopWindowTarget", ruby.class_object())?;
    target.undef_default_alloc_func();
    target.define_method("debug", magnus::method!(target_debug, 0))?;
    // Resolve magnus's lazy class lookups now, on the main Ractor, as
    // tasks/class_lookups.rb asks. The lookups are statics of the library's,
    // so this resolves them for every gem.
    let _ = <NativeEventLoop as magnus::TypedData>::class(ruby);
    let _ = <NativeWindowTarget as magnus::TypedData>::class(ruby);
    Ok(())
}
