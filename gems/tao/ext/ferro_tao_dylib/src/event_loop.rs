// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0

//! tao's `EventLoop` and `EventLoopWindowTarget`, and the run of the loop,
//! for ferro-tao's extension and for another gem's
//! (`gems/tao/docs/contributors/design.md`, "A loop in another gem").
//!
//! The types are this library's, so that a process has one type record for
//! each and every Ferro gem's extension takes the loops another makes
//! (`docs/contributors/adr/010.md`). Their Ruby methods are the extension's.
//!
//! A loop hands each event to a handler written in Rust, and the forms that
//! take a Ruby block are such a handler, which makes Ruby's values of the
//! event and reads back the block's. The loop keeps the GVL and hands it to
//! waiting threads once each turn (`docs/contributors/design/translation.md`,
//! the error rule's paragraph on a crate's run loop;
//! `gems/tao/docs/contributors/design.md`, "The GVL").

use std::cell::RefCell;
use std::convert::Infallible;
use std::rc::Rc;

use ferro_tao_core::thread_bound::ThreadBound;
use magnus::{
    block::Proc, prelude::*, typed_data::Obj, Error, RClass, RObject, Ruby, TryConvert, Value,
};
use tao::event::Event;
use tao::event_loop::{ControlFlow, EventLoop, EventLoopProxy, EventLoopWindowTarget};
use tao::platform::run_return::EventLoopExtRunReturn;

use crate::error::{capture, caught, raised};
use crate::gem;
use crate::values::RubyValue;

/// The user event type of every loop the gem builds so far.
///
/// It is `()`, the type of `EventLoop::new` (tao 0.38.0
/// `src/event_loop.rs:187-195`). Another
/// gem's Rust names it by this alias, so that a user event type of another
/// kind changes one line here (#347).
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

/// The native object of type `T` that `value`, an instance of `Ferro::Tao`'s
/// class `name`, holds in `held`, or `TypeError` for an object of another class.
fn held<T>(value: Value, name: &str, held: &str) -> Result<Obj<T>, Error>
where
    T: magnus::TypedData,
{
    let ruby = Ruby::get_with(value);
    let expected: RClass = gem(&ruby)?.const_get(name)?;
    if !value.is_kind_of(expected) {
        return Err(Error::new(
            ruby.exception_type_error(),
            format!(
                "wrong argument type {} (expected {expected})",
                value.class()
            ),
        ));
    }
    RObject::try_convert(value)?.ivar_get(held)
}

impl NativeWindowTarget {
    /// The target that `value`, a Ruby `EventLoopWindowTarget`, holds. An
    /// `EventLoop` is one too, as Rust's `Deref` makes it.
    ///
    /// # Errors
    ///
    /// `TypeError` for an object of another class.
    pub fn held_by(value: Value) -> Result<Obj<Self>, Error> {
        held(value, "EventLoopWindowTarget", "@native_target")
    }

    /// The target, on the thread that built its loop.
    ///
    /// # Errors
    ///
    /// `ThreadError` on any other thread.
    pub fn get(&self, ruby: &Ruby) -> Result<Rc<RefCell<EventLoopWindowTarget<UserEvent>>>, Error> {
        self.0
            .get()
            .ok_or_else(|| other_thread(ruby, "EventLoopWindowTarget"))
    }

    /// tao's `Debug` text (tao 0.38.0 `src/event_loop.rs:63-67`).
    ///
    /// # Errors
    ///
    /// As [`Self::get`].
    pub fn debug(&self, ruby: &Ruby) -> Result<String, Error> {
        let target = self.get(ruby)?;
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

impl NativeEventLoop {
    /// `EventLoop::new` (tao 0.38.0 `src/event_loop.rs:187-195`), the build
    /// of `EventLoopBuilder::new`.
    ///
    /// # Errors
    ///
    /// `ThreadError` with tao's text on a thread other than the main one, and
    /// `Ferro::Tao::Error` for any other panic of tao's, as without a display.
    pub fn new(ruby: &Ruby) -> Result<Self, Error> {
        // On Linux and Windows, tao's test of the thread is the first thing
        // `EventLoop::new` does, so its panic, which `raised` turns into
        // `ThreadError`, is the refusal.
        #[cfg(target_os = "macos")]
        refuse_off_main_thread(ruby)?;
        let event_loop = caught(ruby, EventLoop::new)?;
        Ok(Self(ThreadBound::new(Some(event_loop))))
    }

    /// The loop that `value`, a Ruby `EventLoop`, holds.
    ///
    /// # Errors
    ///
    /// `TypeError` for an object of another class.
    pub fn held_by(value: Value) -> Result<Obj<Self>, Error> {
        held(value, "EventLoop", "@native")
    }

    /// The Ruby `EventLoop` that holds this loop.
    ///
    /// # Errors
    ///
    /// An exception raised as Ruby makes the object.
    pub fn into_ruby(self, ruby: &Ruby) -> Result<Value, Error> {
        gem(ruby)?
            .const_get::<_, RClass>("EventLoop")?
            .funcall("from_native", (ruby.obj_wrap(self),))
    }

    /// The loop's cell, on the thread that built it.
    fn cell(&self, ruby: &Ruby) -> Result<Rc<RefCell<Option<EventLoop<UserEvent>>>>, Error> {
        self.0.get().ok_or_else(|| other_thread(ruby, "EventLoop"))
    }

    /// tao's `Debug` text (tao 0.38.0 `src/event_loop.rs:57-61`).
    ///
    /// # Errors
    ///
    /// `ThreadError` on a thread other than the one that built the loop,
    /// `RuntimeError` while the loop runs, and `IOError` once `run` has used it
    /// up.
    pub fn debug(&self, ruby: &Ruby) -> Result<String, Error> {
        let cell = self.cell(ruby)?;
        let slot = cell.try_borrow().map_err(|_| running(ruby))?;
        let text = format!("{:?}", slot.as_ref().ok_or_else(|| consumed(ruby))?);
        Ok(text)
    }

    /// A clone of the target the loop derefs to (tao 0.38.0
    /// `src/event_loop.rs:51-55`, `:235-240`).
    ///
    /// # Errors
    ///
    /// As [`Self::debug`].
    pub fn window_target(&self, ruby: &Ruby) -> Result<NativeWindowTarget, Error> {
        let cell = self.cell(ruby)?;
        let slot = cell.try_borrow().map_err(|_| running(ruby))?;
        let event_loop = slot.as_ref().ok_or_else(|| consumed(ruby))?;
        let target: &EventLoopWindowTarget<UserEvent> = event_loop;
        Ok(NativeWindowTarget(ThreadBound::new(target.clone())))
    }

    /// A proxy that wakes the loop from any thread, tao's `create_proxy` (tao
    /// 0.38.0 `src/event_loop.rs:228-232`).
    ///
    /// # Errors
    ///
    /// As [`Self::debug`].
    pub fn create_proxy(&self, ruby: &Ruby) -> Result<EventLoopProxy<UserEvent>, Error> {
        let cell = self.cell(ruby)?;
        let slot = cell.try_borrow().map_err(|_| running(ruby))?;
        let event_loop = slot.as_ref().ok_or_else(|| consumed(ruby))?;
        caught(ruby, || event_loop.create_proxy())
    }

    /// `EventLoopExtRunReturn::run_return` (tao 0.38.0
    /// `src/platform/run_return.rs:36-49`), calling `handler` with each event,
    /// the loop's target, and the control flow as it stands, storing the
    /// control flow it answers, and answering the exit code.
    ///
    /// An error `handler` answers, a panic of its own, or an exception out of
    /// the GVL's hand-off ends the loop as a panic in a Rust callback does: tao
    /// calls back no more, and this raises it once the loop is down (tao 0.38.0
    /// `src/platform_impl/macos/event_loop.rs:224-233`).
    ///
    /// # Errors
    ///
    /// As [`Self::debug`], what `handler` answered, and `Ferro::Tao::Error` for
    /// a panic.
    pub fn run_return(
        &self,
        ruby: &Ruby,
        mut handler: impl FnMut(
            Event<'_, UserEvent>,
            &EventLoopWindowTarget<UserEvent>,
            ControlFlow,
        ) -> Result<ControlFlow, Error>,
    ) -> Result<i32, Error> {
        let cell = self.cell(ruby)?;
        let mut slot = cell.try_borrow_mut().map_err(|_| running(ruby))?;
        let event_loop = slot.as_mut().ok_or_else(|| consumed(ruby))?;
        let mut failure: Option<Error> = None;
        let outcome = capture(|| {
            event_loop.run_return(|event, target, control_flow| {
                let end_of_turn = matches!(event, Event::RedrawEventsCleared);
                let step = |flow| handler(event, target, flow);
                turn(ruby, end_of_turn, step, control_flow, &mut failure);
            })
        });
        match (outcome, failure) {
            (_, Some(error)) => Err(error),
            (Ok(code), None) => Ok(code),
            (Err(panic), None) => Err(raised(ruby, panic)),
        }
    }

    /// Runs the loop as [`Self::run_return`] does, uses it up, and ends the
    /// process with its exit code, through Ruby's `exit`
    /// (`gems/tao/docs/contributors/design.md`, "Run, and the end of the
    /// process").
    ///
    /// # Errors
    ///
    /// Always: `SystemExit`, which ends the process, or what
    /// [`Self::run_return`] raises.
    pub fn run(
        &self,
        ruby: &Ruby,
        handler: impl FnMut(
            Event<'_, UserEvent>,
            &EventLoopWindowTarget<UserEvent>,
            ControlFlow,
        ) -> Result<ControlFlow, Error>,
    ) -> Result<Infallible, Error> {
        let outcome = self.run_return(ruby, handler);
        self.end(ruby, outcome)
    }

    /// Uses the loop up after a run that answered `outcome`, and ends the
    /// process with its exit code.
    fn end(&self, ruby: &Ruby, outcome: Result<i32, Error>) -> Result<Infallible, Error> {
        self.consume(ruby)?;
        Err(exit(ruby, outcome?))
    }

    /// Runs the loop that `event_loop`, a Ruby `EventLoop`, holds, as
    /// `EventLoop#run_return` does: `block` gets each event, the loop's
    /// `EventLoopWindowTarget`, and the control flow, as Ruby's values, and
    /// answers a `ControlFlow`.
    ///
    /// # Errors
    ///
    /// As [`Self::run_return`], with an exception, `break`, or `throw` from
    /// `block` going where it would from `EventLoop#run_return`, `TypeError`
    /// for a block that answers anything else, and `NotImplementedError` for an
    /// event ferro-tao doesn't bind yet.
    pub fn run_return_block(ruby: &Ruby, event_loop: Value, block: Proc) -> Result<i32, Error> {
        let target = block_target(event_loop)?;
        Self::held_by(event_loop)?.run_return(ruby, |event, _, flow| {
            call(ruby, block, target, event, flow)
        })
    }

    /// Runs the loop that `event_loop` holds, as `EventLoop#run` does, with
    /// `block` as [`Self::run_return_block`] has it, and through the object's
    /// `run_return`, which a subclass may define again.
    ///
    /// # Errors
    ///
    /// Always, as [`Self::run`].
    pub fn run_block(ruby: &Ruby, event_loop: Value, block: Proc) -> Result<Infallible, Error> {
        let native = Self::held_by(event_loop)?;
        let outcome = event_loop.funcall_with_block("run_return", (), block);
        native.end(ruby, outcome)
    }

    /// What `run` does to the loop it takes by value (tao 0.38.0
    /// `src/event_loop.rs:220-225`).
    ///
    /// # Errors
    ///
    /// As [`Self::debug`], but for a loop already consumed.
    fn consume(&self, ruby: &Ruby) -> Result<(), Error> {
        let cell = self.cell(ruby)?;
        let taken = cell.try_borrow_mut().map_err(|_| running(ruby))?.take();
        caught(ruby, || drop(taken))
    }
}

/// The `SystemExit` that Ruby's `exit` raises with `code`.
fn exit(ruby: &Ruby, code: i32) -> Error {
    match ruby.module_kernel().funcall::<_, _, Value>("exit", (code,)) {
        Ok(_) => Error::new(
            ruby.exception_runtime_error(),
            "Kernel.exit returned, and Ferro::Tao::EventLoop#run can't",
        ),
        Err(exit) => exit,
    }
}

/// The `EventLoopWindowTarget` that the block of `event_loop`'s run gets, the
/// same object at every event.
fn block_target(event_loop: Value) -> Result<Value, Error> {
    NativeEventLoop::held_by(event_loop)?;
    RObject::try_convert(event_loop)?.ivar_get("@window_target")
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

/// One call of tao's callback: `step` answers the control flow to store, and at
/// the end of each turn, the GVL goes to waiting threads. Once a step has
/// failed, none runs again: the loop only exits.
fn turn(
    ruby: &Ruby,
    end_of_turn: bool,
    step: impl FnOnce(ControlFlow) -> Result<ControlFlow, Error>,
    control_flow: &mut ControlFlow,
    failure: &mut Option<Error>,
) {
    if failure.is_some() {
        *control_flow = ControlFlow::Exit;
        return;
    }
    let stepped = caught(ruby, || {
        let flow = step(*control_flow)?;
        if end_of_turn {
            hand_over(ruby)?;
        }
        Ok(flow)
    });
    match stepped.and_then(|flow| flow) {
        Ok(flow) => *control_flow = flow,
        Err(error) => {
            *failure = Some(error);
            *control_flow = ControlFlow::Exit;
        }
    }
}

/// Calls `block` with the event, the target, and the control flow as Ruby's
/// values, and reads back the control flow it answers.
fn call(
    ruby: &Ruby,
    block: Proc,
    target: Value,
    event: Event<'_, UserEvent>,
    flow: ControlFlow,
) -> Result<ControlFlow, Error> {
    let answer: Value = block.call((event.into_ruby(ruby)?, target, flow.into_ruby(ruby)?))?;
    ControlFlow::from_ruby(answer)
}

/// Hands the GVL to any thread that waits for it, through `Thread.pass`,
/// which magnus calls under `rb_protect`, so an interrupt it runs, such
/// as a signal's handler or `Thread#raise`, comes back as an `Error`.
fn hand_over(ruby: &Ruby) -> Result<(), Error> {
    let _: Value = ruby.class_thread().funcall("pass", ())?;
    Ok(())
}
