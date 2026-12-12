// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0

//! tao's `EventLoop` and `EventLoopWindowTarget`, and the run of the loop.
//!
//! Ruby's `EventLoop#run_return` hands `run_return` here a handler, a
//! lambda that takes an event and the control flow as tagged Arrays
//! (`raw.rs`), calls the caller's block with the Ruby values, and answers
//! the block's control flow as a tagged Array. The loop keeps the GVL and
//! hands it to waiting threads once each turn
//! (`docs/contributors/design/translation.md`, the error rule's paragraph
//! on a crate's run loop; `gems/tao/docs/contributors/design.md`, "The
//! run of the loop").

use std::cell::RefCell;
use std::rc::Rc;
use std::time::Instant;

use magnus::{block::Proc, prelude::*, Error, RModule, Ruby, Value};
use tao::event::Event;
use tao::event_loop::{ControlFlow, EventLoop, EventLoopWindowTarget};
use tao::platform::run_return::EventLoopExtRunReturn;

use crate::panic::{capture, raised};
use crate::raw;
use crate::thread_bound::ThreadBound;

/// The user event type of every loop the gem builds so far: `()`, the
/// type of `EventLoop::new` (tao 0.38.0 `src/event_loop.rs:187-195`).
pub type UserEvent = ();

/// A tao `EventLoop`, bound to the thread that built it, and gone once
/// `run` consumes it.
#[magnus::wrap(class = "Ferro::Tao::Native::EventLoop", free_immediately, size)]
pub struct NativeEventLoop(ThreadBound<Option<EventLoop<UserEvent>>>);

/// A tao `EventLoopWindowTarget`, bound to the thread that built its loop.
#[magnus::wrap(
    class = "Ferro::Tao::Native::EventLoopWindowTarget",
    free_immediately,
    size
)]
pub struct NativeWindowTarget(ThreadBound<EventLoopWindowTarget<UserEvent>>);

impl NativeWindowTarget {
    /// The target, on the thread that built its loop.
    pub fn get(&self, ruby: &Ruby) -> Result<Rc<RefCell<EventLoopWindowTarget<UserEvent>>>, Error> {
        self.0
            .get()
            .ok_or_else(|| other_thread(ruby, "EventLoopWindowTarget"))
    }

    /// `Native::EventLoopWindowTarget#debug`: tao's `Debug` text (tao
    /// 0.38.0 `src/event_loop.rs:63-67`).
    fn debug(ruby: &Ruby, rb_self: &Self) -> Result<String, Error> {
        let target = rb_self.get(ruby)?;
        let text = format!("{:?}", target.borrow());
        Ok(text)
    }
}

/// `ThreadError` for a call on a thread other than the one that built the
/// loop, which Rust's `!Send` refuses when it compiles.
fn other_thread(ruby: &Ruby, name: &str) -> Error {
    Error::new(
        ruby.exception_thread_error(),
        format!("Ferro::Tao::{name} belongs to the thread that built its event loop"),
    )
}

/// tao's macOS refusal of a thread other than the main one, made before
/// tao's `EventLoop::new` registers its run loop observers on the current
/// thread, which it does before its own test (tao 0.38.0
/// `src/platform_impl/macos/event_loop.rs:161-168`).
#[cfg(target_os = "macos")]
fn refuse_off_main_thread(ruby: &Ruby) -> Result<(), Error> {
    if objc2::MainThreadMarker::new().is_some() {
        Ok(())
    } else {
        Err(Error::new(
            ruby.exception_thread_error(),
            "on macOS, `EventLoop` must be created on the main thread!",
        ))
    }
}

/// `Native.event_loop_new`: `EventLoop::new` (tao 0.38.0
/// `src/event_loop.rs:187-195`), the build of `EventLoopBuilder::new`.
fn event_loop_new(ruby: &Ruby) -> Result<NativeEventLoop, Error> {
    // On Linux and Windows, tao's test of the thread is the first thing
    // `EventLoop::new` does, so its panic, which `raised` turns into
    // `ThreadError`, is the refusal.
    #[cfg(target_os = "macos")]
    refuse_off_main_thread(ruby)?;
    let event_loop = capture(EventLoop::new).map_err(|panic| raised(ruby, panic))?;
    Ok(NativeEventLoop(ThreadBound::new(Some(event_loop))))
}

impl NativeEventLoop {
    /// The loop's cell, on the thread that built it.
    fn cell(&self, ruby: &Ruby) -> Result<Rc<RefCell<Option<EventLoop<UserEvent>>>>, Error> {
        self.0.get().ok_or_else(|| other_thread(ruby, "EventLoop"))
    }

    /// `Native::EventLoop#debug`: tao's `Debug` text (tao 0.38.0
    /// `src/event_loop.rs:57-61`).
    fn debug(ruby: &Ruby, rb_self: &Self) -> Result<String, Error> {
        let cell = rb_self.cell(ruby)?;
        let slot = cell.try_borrow().map_err(|_| running(ruby))?;
        let text = format!("{:?}", slot.as_ref().ok_or_else(|| consumed(ruby))?);
        Ok(text)
    }

    /// `Native::EventLoop#window_target`: a clone of the target the loop
    /// derefs to (tao 0.38.0 `src/event_loop.rs:51-55`, `:235-240`).
    fn window_target(ruby: &Ruby, rb_self: &Self) -> Result<NativeWindowTarget, Error> {
        let cell = rb_self.cell(ruby)?;
        let slot = cell.try_borrow().map_err(|_| running(ruby))?;
        let event_loop = slot.as_ref().ok_or_else(|| consumed(ruby))?;
        let target: &EventLoopWindowTarget<UserEvent> = event_loop;
        Ok(NativeWindowTarget(ThreadBound::new(target.clone())))
    }

    /// `Native::EventLoop#run_return`: `EventLoopExtRunReturn::run_return`
    /// (tao 0.38.0 `src/platform/run_return.rs:36-49`), calling `handler`
    /// for each event, and answering the exit code.
    ///
    /// An exception or other jump out of `handler`, or out of the GVL's
    /// hand-off, ends the loop as a panic in a Rust callback does: tao
    /// calls back no more, and `run_return` raises it once the loop is
    /// down (tao 0.38.0 `src/platform_impl/macos/event_loop.rs:224-233`).
    fn run_return(ruby: &Ruby, rb_self: &Self, handler: Proc) -> Result<i32, Error> {
        let cell = rb_self.cell(ruby)?;
        let mut slot = cell.try_borrow_mut().map_err(|_| running(ruby))?;
        let event_loop = slot.as_mut().ok_or_else(|| consumed(ruby))?;
        let mut failure: Option<Error> = None;
        let outcome = capture(|| {
            event_loop.run_return(|event, _target, control_flow| {
                turn(ruby, handler, &event, control_flow, &mut failure);
            })
        });
        match (outcome, failure) {
            (_, Some(error)) => Err(error),
            (Ok(code), None) => Ok(code),
            (Err(panic), None) => Err(raised(ruby, panic)),
        }
    }

    /// `Native::EventLoop#consume`: what `run` does to the loop it takes
    /// by value (tao 0.38.0 `src/event_loop.rs:220-225`).
    fn consume(ruby: &Ruby, rb_self: &Self) -> Result<(), Error> {
        let cell = rb_self.cell(ruby)?;
        let taken = cell.try_borrow_mut().map_err(|_| running(ruby))?.take();
        drop(taken);
        Ok(())
    }
}

/// `RuntimeError` for a call on a loop that runs, which Rust's borrow
/// checker refuses when it compiles, since `run_return` borrows the loop
/// mutably while it runs.
fn running(ruby: &Ruby) -> Error {
    Error::new(
        ruby.exception_runtime_error(),
        "can't use Ferro::Tao::EventLoop while it runs",
    )
}

/// `IOError` for a loop that `run` consumed, as a closed `IO` raises.
fn consumed(ruby: &Ruby) -> Error {
    Error::new(
        ruby.exception_io_error(),
        "Ferro::Tao::EventLoop consumed by EventLoop#run",
    )
}

/// One call of tao's callback: drop the windows the collector freed on
/// this thread (`window.rs`), hand the event to Ruby and store the control
/// flow Ruby answers, and at the end of each turn, hand the GVL to waiting
/// threads. Once Ruby has raised, nothing more reaches Ruby: the loop only
/// exits.
fn turn(
    ruby: &Ruby,
    handler: Proc,
    event: &Event<'_, UserEvent>,
    control_flow: &mut ControlFlow,
    failure: &mut Option<Error>,
) {
    crate::window::exhume();
    if failure.is_some() {
        *control_flow = ControlFlow::Exit;
        return;
    }
    let end_of_turn = matches!(event, Event::RedrawEventsCleared);
    let step = capture(|| {
        let flow = deliver(ruby, handler, event, *control_flow)?;
        if end_of_turn {
            hand_over(ruby)?;
        }
        Ok(flow)
    });
    match step {
        Ok(Ok(flow)) => *control_flow = flow,
        Ok(Err(error)) => {
            *failure = Some(error);
            *control_flow = ControlFlow::Exit;
        }
        Err(panic) => {
            *failure = Some(raised(ruby, panic));
            *control_flow = ControlFlow::Exit;
        }
    }
}

/// Calls `handler` with the event and the control flow, and reads back
/// the control flow it answers.
fn deliver(
    ruby: &Ruby,
    handler: Proc,
    event: &Event<'_, UserEvent>,
    control_flow: ControlFlow,
) -> Result<ControlFlow, Error> {
    let now = Instant::now();
    let event = raw::event(ruby, event, now)?;
    let flow = raw::control_flow(ruby, control_flow, now);
    let answer: Value = handler.call((event, flow))?;
    raw::control_flow_from(ruby, answer, Instant::now())
}

/// Hands the GVL to any thread that waits for it, through `Thread.pass`,
/// which magnus calls under `rb_protect`, so an interrupt it runs, such
/// as a signal's handler or `Thread#raise`, comes back as an `Error`.
fn hand_over(ruby: &Ruby) -> Result<(), Error> {
    let _: Value = ruby.class_thread().funcall("pass", ())?;
    Ok(())
}

/// Defines the native classes and functions of the event loop.
pub fn define(ruby: &Ruby, native: RModule) -> Result<(), Error> {
    native.define_singleton_method("event_loop_new", magnus::function!(event_loop_new, 0))?;
    let event_loop = native.define_class("EventLoop", ruby.class_object())?;
    event_loop.undef_default_alloc_func();
    event_loop.define_method(
        "window_target",
        magnus::method!(NativeEventLoop::window_target, 0),
    )?;
    event_loop.define_method(
        "run_return",
        magnus::method!(NativeEventLoop::run_return, 1),
    )?;
    event_loop.define_method("consume", magnus::method!(NativeEventLoop::consume, 0))?;
    event_loop.define_method("debug", magnus::method!(NativeEventLoop::debug, 0))?;
    let target = native.define_class("EventLoopWindowTarget", ruby.class_object())?;
    target.undef_default_alloc_func();
    target.define_method("debug", magnus::method!(NativeWindowTarget::debug, 0))?;
    // Resolve magnus's lazy class lookups now, on the main Ractor, as
    // tasks/class_lookups.rb asks.
    let _ = <NativeEventLoop as magnus::TypedData>::class(ruby);
    let _ = <NativeWindowTarget as magnus::TypedData>::class(ruby);
    Ok(())
}
