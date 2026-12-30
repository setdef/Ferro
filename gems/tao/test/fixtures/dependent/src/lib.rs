// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0

//! The extension `test/dependent_extension.rb` builds. Ruby calls
//! `Init_dependent` when it loads it, which defines `FerroTaoDependent` with
//! magnus's code. Its functions take and make tao's values as the Ruby objects
//! ferro-tao gives its users, and run tao's event loop, all through ferro-tao's
//! library, so the extension imports tao's code from it by name.

// rustc links a crate only where the code names it, so naming the dylib
// crates is what makes rustc take rb-sys, bytes, and magnus from the shared
// libraries.
use ferro_bytes_dylib as _;
use ferro_magnus_dylib as _;
use ferro_rb_sys_dylib as _;

use std::fmt::Debug;

use ferro_tao_dylib::{NativeEventLoop, NativeWindowTarget, RubyValue, UserEvent};
use magnus::{block::Proc, function, prelude::*, Error, RArray, Ruby, Value};
use tao::event::{
    DeviceEvent, DeviceId, ElementState, Event, MouseButton, MouseScrollDelta, RawKeyEvent,
    StartCause, TouchPhase,
};
use tao::event_loop::ControlFlow;
use tao::keyboard::{KeyCode, ModifiersState, NativeKeyCode};

/// tao's `Debug` text of the value `value` stands for, and that value as a Ruby
/// object again.
fn through<T: RubyValue + Debug>(ruby: &Ruby, value: Value) -> Result<(String, Value), Error> {
    let value = T::from_ruby(value)?;
    let text = format!("{value:?}");
    Ok((text, value.into_ruby(ruby)?))
}

/// `value`, whose enum or class in `Ferro::Tao` is `name`, taken as tao's
/// value: tao's `Debug` text of it, and the Ruby object made of it again.
fn pass(ruby: &Ruby, name: String, value: Value) -> Result<(String, Value), Error> {
    match name.as_str() {
        "ControlFlow" => through::<ControlFlow>(ruby, value),
        "DeviceEvent" => through::<DeviceEvent>(ruby, value),
        "DeviceId" => through::<DeviceId>(ruby, value),
        "ElementState" => through::<ElementState>(ruby, value),
        "Event" => through::<Event<'_, UserEvent>>(ruby, value),
        "KeyCode" => through::<KeyCode>(ruby, value),
        "ModifiersState" => through::<ModifiersState>(ruby, value),
        "MouseButton" => through::<MouseButton>(ruby, value),
        "MouseScrollDelta" => through::<MouseScrollDelta>(ruby, value),
        "NativeKeyCode" => through::<NativeKeyCode>(ruby, value),
        "RawKeyEvent" => through::<RawKeyEvent>(ruby, value),
        "StartCause" => through::<StartCause>(ruby, value),
        "TouchPhase" => through::<TouchPhase>(ruby, value),
        _ => Err(Error::new(ruby.exception_arg_error(), name)),
    }
}

/// A Ruby `EventLoop` that this extension built.
fn event_loop_new(ruby: &Ruby) -> Result<Value, Error> {
    NativeEventLoop::new(ruby)?.into_ruby(ruby)
}

/// `EventLoop#run_return` of `event_loop` with `block`.
fn run_return(ruby: &Ruby, event_loop: Value, block: Proc) -> Result<i32, Error> {
    NativeEventLoop::run_return_block(ruby, event_loop, block)
}

/// `EventLoop#run` of `event_loop` with `block`.
fn run(ruby: &Ruby, event_loop: Value, block: Proc) -> Result<(), Error> {
    NativeEventLoop::run_block(ruby, event_loop, block).map(|never| match never {})
}

/// `EventLoop#debug` of `event_loop`.
fn event_loop_debug(ruby: &Ruby, event_loop: Value) -> Result<String, Error> {
    NativeEventLoop::held_by(event_loop)?.debug(ruby)
}

/// `EventLoopWindowTarget#debug` of `target`.
fn target_debug(ruby: &Ruby, target: Value) -> Result<String, Error> {
    NativeWindowTarget::held_by(target)?.debug(ruby)
}

/// Runs `event_loop` with a handler written in Rust, which wakes the loop once
/// through a proxy from another thread, and ends it with code 5 at the event
/// the proxy sent. Answers the exit code and tao's `Debug` text of each event.
fn run_until_woken(ruby: &Ruby, event_loop: Value) -> Result<(i32, RArray), Error> {
    let native = NativeEventLoop::held_by(event_loop)?;
    let proxy = native.create_proxy(ruby)?;
    let sender = std::thread::spawn(move || proxy.send_event(()).is_ok());
    let seen = ruby.ary_new();
    let code = native.run_return(ruby, |event, _target, _flow| {
        seen.push(format!("{event:?}"))?;
        Ok(match event {
            Event::UserEvent(()) => ControlFlow::ExitWithCode(5),
            _ => ControlFlow::Wait,
        })
    })?;
    if !sender.join().unwrap_or(false) {
        return Err(Error::new(
            ruby.exception_runtime_error(),
            "the loop had closed",
        ));
    }
    Ok((code, seen))
}

/// Runs `event_loop` with a handler written in Rust that ends it with `code`,
/// and so the process.
fn run_to_exit(ruby: &Ruby, event_loop: Value, code: i32) -> Result<(), Error> {
    NativeEventLoop::held_by(event_loop)?
        .run(ruby, |_event, _target, _flow| {
            Ok(ControlFlow::ExitWithCode(code))
        })
        .map(|never| match never {})
}

/// Runs `event_loop` with a handler written in Rust that fails at the first
/// event: with a panic where `panics`, and with an `ArgumentError` elsewhere.
fn run_failing(ruby: &Ruby, event_loop: Value, panics: bool) -> Result<i32, Error> {
    NativeEventLoop::held_by(event_loop)?.run_return(ruby, |_event, _target, _flow| {
        assert!(!panics, "from the handler");
        Err(Error::new(ruby.exception_arg_error(), "from the handler"))
    })
}

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    let module = ruby.define_module("FerroTaoDependent")?;
    module.define_singleton_method("pass", function!(pass, 2))?;
    module.define_singleton_method("event_loop_new", function!(event_loop_new, 0))?;
    module.define_singleton_method("run_return", function!(run_return, 2))?;
    module.define_singleton_method("run", function!(run, 2))?;
    module.define_singleton_method("event_loop_debug", function!(event_loop_debug, 1))?;
    module.define_singleton_method("target_debug", function!(target_debug, 1))?;
    module.define_singleton_method("run_until_woken", function!(run_until_woken, 1))?;
    module.define_singleton_method("run_to_exit", function!(run_to_exit, 2))?;
    module.define_singleton_method("run_failing", function!(run_failing, 2))?;
    Ok(())
}
