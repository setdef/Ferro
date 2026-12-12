// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0

//! tao's `Window`, `WindowId`, and the build of a `WindowBuilder`.
//!
//! Ruby's `WindowBuilder` keeps the setters it was given, in order, and
//! `window_build` replays them on tao's builder before it builds, as
//! ferro-rfd's builders do (`gems/rfd/docs/contributors/design.md`,
//! "Replay"), so each setter's logic stays tao's.
//!
//! tao's `Window` is `Send` and `Sync` on every system, but its `Drop`
//! reaches the system on the thread that drops it: GTK's `destroy` on
//! Linux (tao 0.38.0 `src/platform_impl/linux/window.rs:1094-1100`),
//! `AppKit`'s `close` through a synchronous hop to the main thread on macOS
//! (`src/platform_impl/macos/window.rs:649-655`, dispatch2 0.3.1
//! `src/main_thread_bound.rs:29-46`), and a posted message on Windows
//! (`src/platform_impl/windows/window.rs:1082-1090`). Ruby's garbage
//! collector frees an object on whichever thread sweeps it, in the middle
//! of whatever that thread was doing. So a window the collector frees goes
//! to a graveyard, and the next turn of an event loop on the thread that
//! built it drops it there (`gems/tao/docs/contributors/design.md`, "A
//! window's life").

use std::cell::RefCell;
use std::cmp::Ordering;
use std::hash::{DefaultHasher, Hash, Hasher};
use std::sync::{Mutex, PoisonError};
use std::thread::{self, ThreadId};

use magnus::{prelude::*, Error, RArray, RModule, Ruby, Symbol, Value};
use tao::dpi::PhysicalSize;
use tao::window::{Window, WindowBuilder, WindowId};

use crate::dpi;
use crate::event_loop::NativeWindowTarget;
use crate::panic::{capture, raised};

/// A tao `WindowId`.
#[magnus::wrap(class = "Ferro::Tao::Native::WindowId", free_immediately, size)]
pub struct NativeWindowId(pub WindowId);

impl NativeWindowId {
    /// `Native::WindowId#eql`: tao's derived `PartialEq` (tao 0.38.0
    /// `src/window.rs:104`).
    fn eql(&self, other: &Self) -> bool {
        self.0 == other.0
    }

    /// `Native::WindowId#cmp`: tao's derived `Ord`, as `<=>` answers it.
    fn cmp(&self, other: &Self) -> i8 {
        match self.0.cmp(&other.0) {
            Ordering::Less => -1,
            Ordering::Equal => 0,
            Ordering::Greater => 1,
        }
    }

    /// `Native::WindowId#hash`: tao's derived `Hash`, fed to std's
    /// `DefaultHasher`, whose keys are fixed, so equal ids hash alike.
    fn hash(&self) -> u64 {
        let mut hasher = DefaultHasher::new();
        self.0.hash(&mut hasher);
        hasher.finish()
    }

    /// `Native::WindowId#debug`: tao's derived `Debug` text.
    fn debug(&self) -> String {
        format!("{:?}", self.0)
    }
}

/// `Native.window_id_dummy`: `WindowId::dummy` (tao 0.38.0
/// `src/window.rs:107-116`).
fn window_id_dummy() -> NativeWindowId {
    // SAFETY: tao marks `dummy` unsafe only because "Passing this into a tao
    // function will result in undefined behavior" (tao 0.38.0
    // `src/window.rs:108-113`); each platform's `dummy` builds a plain value
    // (`src/platform_impl/windows/mod.rs:138-142`, `linux/window.rs:42-46`,
    // `macos/window.rs:34-38`). The gem passes a `WindowId` to no tao function:
    // `NativeWindowId` only compares, hashes, and formats it.
    // test_window.rb's test_a_dummy_window_id_equals_itself calls it.
    #[allow(unsafe_code)]
    let id = unsafe { WindowId::dummy() };
    NativeWindowId(id)
}

/// Values the collector freed, each with the thread that made it, waiting
/// for that thread to drop them.
struct Graveyard<T> {
    buried: Mutex<Vec<(ThreadId, T)>>,
}

impl<T> Graveyard<T> {
    const fn new() -> Self {
        Self {
            buried: Mutex::new(Vec::new()),
        }
    }

    /// Keeps `value` for `owner`, whatever thread calls.
    fn bury(&self, owner: ThreadId, value: T) {
        self.buried
            .lock()
            .unwrap_or_else(PoisonError::into_inner)
            .push((owner, value));
    }

    /// Drops every value the calling thread made. Each drop runs outside
    /// the lock, under `catch_unwind`, since dropping a window can make tao
    /// queue an event or free another value.
    fn exhume(&self) {
        let current = thread::current().id();
        let mut buried = self.buried.lock().unwrap_or_else(PoisonError::into_inner);
        let (due, rest): (Vec<_>, Vec<_>) =
            buried.drain(..).partition(|(owner, _)| *owner == current);
        *buried = rest;
        drop(buried);
        for (_, value) in due {
            let _ = capture(|| drop(value));
        }
    }
}

/// Windows the collector freed, waiting for the next turn of an event loop
/// on the thread that built each.
static WINDOWS: Graveyard<Window> = Graveyard::new();

/// Drops every window the collector freed that the calling thread built.
pub fn exhume() {
    WINDOWS.exhume();
}

/// A tao `Window`, with the thread that built it, and gone once dropped.
#[magnus::wrap(class = "Ferro::Tao::Native::Window", free_immediately, size)]
pub struct NativeWindow {
    owner: ThreadId,
    window: RefCell<Option<Window>>,
}

impl Drop for NativeWindow {
    /// The collector's free: never tao's `Drop` here, which would reach the
    /// system from inside the sweep.
    fn drop(&mut self) {
        if let Some(window) = self.window.get_mut().take() {
            WINDOWS.bury(self.owner, window);
        }
    }
}

/// `ThreadError` for a window used on a thread other than the one that
/// built it, which the gem does not bind yet
/// (`gems/tao/docs/contributors/design.md`, "What the gem binds so far").
fn other_thread(ruby: &Ruby) -> Error {
    Error::new(
        ruby.exception_thread_error(),
        "ferro-tao does not bind a Ferro::Tao::Window used off the thread that built it yet",
    )
}

/// `IOError` for a window that was dropped, as a closed `IO` raises.
fn dropped(ruby: &Ruby) -> Error {
    Error::new(ruby.exception_io_error(), "Ferro::Tao::Window was dropped")
}

impl NativeWindow {
    /// Runs `call` with the window, on the thread that built it, catching
    /// a panic.
    pub fn with<T>(&self, ruby: &Ruby, call: impl FnOnce(&Window) -> T) -> Result<T, Error> {
        if thread::current().id() != self.owner {
            return Err(other_thread(ruby));
        }
        let slot = self.window.borrow();
        let window = slot.as_ref().ok_or_else(|| dropped(ruby))?;
        capture(|| call(window)).map_err(|panic| raised(ruby, panic))
    }

    /// `Native::Window#id`: `Window::id` (tao 0.38.0 `src/window.rs:648-653`).
    fn id(ruby: &Ruby, rb_self: &Self) -> Result<NativeWindowId, Error> {
        rb_self.with(ruby, |window| NativeWindowId(window.id()))
    }

    /// `Native::Window#scale_factor`: `Window::scale_factor` (tao 0.38.0
    /// `src/window.rs:669-672`).
    fn scale_factor(ruby: &Ruby, rb_self: &Self) -> Result<f64, Error> {
        rb_self.with(ruby, Window::scale_factor)
    }

    /// `Native::Window#request_redraw`: `Window::request_redraw` (tao
    /// 0.38.0 `src/window.rs:690-693`).
    fn request_redraw(ruby: &Ruby, rb_self: &Self) -> Result<(), Error> {
        rb_self.with(ruby, Window::request_redraw)
    }

    /// `Native::Window#inner_size`: `Window::inner_size` (tao 0.38.0
    /// `src/window.rs:761-764`), as its width and height.
    fn inner_size(ruby: &Ruby, rb_self: &Self) -> Result<(u32, u32), Error> {
        let size: PhysicalSize<u32> = rb_self.with(ruby, Window::inner_size)?;
        Ok((size.width, size.height))
    }

    /// `Native::Window#title`: `Window::title` (tao 0.38.0
    /// `src/window.rs:841-844`).
    fn title(ruby: &Ruby, rb_self: &Self) -> Result<String, Error> {
        rb_self.with(ruby, Window::title)
    }

    /// `Native::Window#set_title`: `Window::set_title` (tao 0.38.0
    /// `src/window.rs:831-834`).
    fn set_title(ruby: &Ruby, rb_self: &Self, title: String) -> Result<(), Error> {
        rb_self.with(ruby, move |window| window.set_title(&title))
    }

    /// `Native::Window#set_visible`: `Window::set_visible` (tao 0.38.0
    /// `src/window.rs:853-856`).
    fn set_visible(ruby: &Ruby, rb_self: &Self, visible: bool) -> Result<(), Error> {
        rb_self.with(ruby, |window| window.set_visible(visible))
    }

    /// `Native::Window#is_visible`: `Window::is_visible` (tao 0.38.0
    /// `src/window.rs:1003-1006`).
    fn is_visible(ruby: &Ruby, rb_self: &Self) -> Result<bool, Error> {
        rb_self.with(ruby, Window::is_visible)
    }

    /// `Native::Window#debug`: tao's `Debug` text (tao 0.38.0
    /// `src/window.rs:75-79`).
    fn debug(ruby: &Ruby, rb_self: &Self) -> Result<String, Error> {
        rb_self.with(ruby, |window| format!("{window:?}"))
    }

    /// `Native::Window#drop`: Rust's `drop` of the window, which runs tao's
    /// `Drop` (tao 0.38.0 `src/window.rs:81-91`) here, on the thread that
    /// built it. A second drop does nothing.
    fn drop(ruby: &Ruby, rb_self: &Self) -> Result<(), Error> {
        if thread::current().id() != rb_self.owner {
            return Err(other_thread(ruby));
        }
        let taken = rb_self
            .window
            .try_borrow_mut()
            .map_err(|_| dropped(ruby))?
            .take();
        capture(|| drop(taken)).map_err(|panic| raised(ruby, panic))
    }

    /// `Native::Window#dropped`: whether the window was dropped.
    fn dropped(&self) -> bool {
        self.window.borrow().is_none()
    }
}

/// tao's builder with each recorded setter replayed on it, in order: a
/// setter's name as a Symbol and its argument.
fn replay(ruby: &Ruby, steps: RArray) -> Result<WindowBuilder, Error> {
    let mut builder = WindowBuilder::new();
    for step in steps {
        let step = RArray::try_convert(step)?;
        let name: Symbol = step.entry(0)?;
        builder = match name.name()?.as_ref() {
            "with_title" => builder.with_title(step.entry::<String>(1)?),
            "with_visible" => builder.with_visible(step.entry::<bool>(1)?),
            "with_inner_size" => builder.with_inner_size(dpi::size(ruby, step.entry(1)?)?),
            other => {
                return Err(Error::new(
                    ruby.exception_arg_error(),
                    format!("no WindowBuilder setter {other}"),
                ))
            }
        };
    }
    Ok(builder)
}

/// `Native.window_build`: `WindowBuilder::build` (tao 0.38.0
/// `src/window.rs:619-631`) on the target's thread. Answers `[:Ok,
/// window]`, or `[:Err, text, debug]` with tao's `OsError` as its
/// `Display` and `Debug` texts (`src/error.rs:22-27`, `:47-55`), which the
/// gem's Ruby raises.
fn window_build(ruby: &Ruby, target: &NativeWindowTarget, steps: RArray) -> Result<Value, Error> {
    let builder = replay(ruby, steps)?;
    let target = target.get(ruby)?;
    let built = capture(|| builder.build(&target.borrow())).map_err(|panic| raised(ruby, panic))?;
    let answer = ruby.ary_new_capa(3);
    match built {
        Ok(window) => {
            answer.push(ruby.to_symbol("Ok"))?;
            answer.push(NativeWindow {
                owner: thread::current().id(),
                window: RefCell::new(Some(window)),
            })?;
        }
        Err(error) => {
            answer.push(ruby.to_symbol("Err"))?;
            answer.push(error.to_string())?;
            answer.push(format!("{error:?}"))?;
        }
    }
    Ok(answer.as_value())
}

/// `Native.window_builder_debug`: tao's `Debug` text of the builder the
/// steps make (tao 0.38.0 `src/window.rs:129-136`).
fn window_builder_debug(ruby: &Ruby, steps: RArray) -> Result<String, Error> {
    Ok(format!("{:?}", replay(ruby, steps)?))
}

/// Defines the native window classes and functions.
pub fn define(ruby: &Ruby, native: RModule) -> Result<(), Error> {
    native.define_singleton_method("window_id_dummy", magnus::function!(window_id_dummy, 0))?;
    native.define_singleton_method("window_build", magnus::function!(window_build, 2))?;
    native.define_singleton_method(
        "window_builder_debug",
        magnus::function!(window_builder_debug, 1),
    )?;
    let id = native.define_class("WindowId", ruby.class_object())?;
    id.undef_default_alloc_func();
    id.define_method("eql", magnus::method!(NativeWindowId::eql, 1))?;
    id.define_method("cmp", magnus::method!(NativeWindowId::cmp, 1))?;
    id.define_method("hash", magnus::method!(NativeWindowId::hash, 0))?;
    id.define_method("debug", magnus::method!(NativeWindowId::debug, 0))?;
    let window = native.define_class("Window", ruby.class_object())?;
    window.undef_default_alloc_func();
    window.define_method("id", magnus::method!(NativeWindow::id, 0))?;
    window.define_method(
        "scale_factor",
        magnus::method!(NativeWindow::scale_factor, 0),
    )?;
    window.define_method(
        "request_redraw",
        magnus::method!(NativeWindow::request_redraw, 0),
    )?;
    window.define_method("inner_size", magnus::method!(NativeWindow::inner_size, 0))?;
    window.define_method("title", magnus::method!(NativeWindow::title, 0))?;
    window.define_method("set_title", magnus::method!(NativeWindow::set_title, 1))?;
    window.define_method("set_visible", magnus::method!(NativeWindow::set_visible, 1))?;
    window.define_method("is_visible", magnus::method!(NativeWindow::is_visible, 0))?;
    window.define_method("debug", magnus::method!(NativeWindow::debug, 0))?;
    window.define_method("drop", magnus::method!(NativeWindow::drop, 0))?;
    window.define_method("dropped", magnus::method!(NativeWindow::dropped, 0))?;
    // Resolve magnus's lazy class lookups now, on the main Ractor, as
    // tasks/class_lookups.rb asks.
    let _ = <NativeWindowId as magnus::TypedData>::class(ruby);
    let _ = <NativeWindow as magnus::TypedData>::class(ruby);
    crate::handles::define(native)
}

#[cfg(test)]
mod tests {
    use super::Graveyard;
    use std::sync::atomic::{AtomicUsize, Ordering};
    use std::sync::Arc;
    use std::thread;

    /// Counts its drops.
    struct Probe(Arc<AtomicUsize>);

    impl Drop for Probe {
        fn drop(&mut self) {
            self.0.fetch_add(1, Ordering::SeqCst);
        }
    }

    #[test]
    fn a_value_buried_on_its_owner_thread_waits_for_the_next_exhume() {
        let graveyard = Graveyard::new();
        let drops = Arc::new(AtomicUsize::new(0));
        graveyard.bury(thread::current().id(), Probe(Arc::clone(&drops)));
        assert_eq!(
            drops.load(Ordering::SeqCst),
            0,
            "dropped where it was buried"
        );
        graveyard.exhume();
        assert_eq!(drops.load(Ordering::SeqCst), 1);
        graveyard.exhume();
        assert_eq!(drops.load(Ordering::SeqCst), 1);
    }

    #[test]
    fn a_value_buried_on_another_thread_waits_for_its_owner() {
        let graveyard = Arc::new(Graveyard::new());
        let drops = Arc::new(AtomicUsize::new(0));
        let owner = thread::current().id();
        let (other_graveyard, other_drops) = (Arc::clone(&graveyard), Arc::clone(&drops));
        thread::spawn(move || {
            other_graveyard.bury(owner, Probe(other_drops));
            other_graveyard.exhume();
        })
        .join()
        .expect("the other thread ran");
        assert_eq!(drops.load(Ordering::SeqCst), 0, "dropped off its owner");
        graveyard.exhume();
        assert_eq!(drops.load(Ordering::SeqCst), 1, "its owner dropped it");
    }
}
