// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0 OR MIT

//! global-hotkey's event channel and handler (global-hotkey 0.11.0
//! `src/lib.rs:83-133`).
//!
//! global-hotkey keeps its channel in a static whose sender never drops,
//! so every function here reads that one channel. Its handler runs on the
//! thread that saw the key, where no Ruby may run, so the handler this
//! module installs only forwards each event to a second static channel,
//! which a Ruby thread drains.

use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, LazyLock};
use std::time::Instant;

use crossbeam_channel::{unbounded, Receiver, RecvError, RecvTimeoutError, Sender, TryRecvError};
use ferro_global_hotkey_core::error::{panicked, Failure};
use ferro_global_hotkey_core::events::{
    converted_text, error_text, instant_after, iter_debug, receive_failure, timeout,
};
use ferro_global_hotkey_core::gvl::Received;
use ferro_global_hotkey_core::{capture, guarded, panic_of};
use ferro_global_hotkey_dylib::global_hotkey::{GlobalHotKeyEvent, HotKeyState};
use magnus::{Error, RArray, RString, Ruby, Symbol};

use crate::error::settle;
use crate::shielded;
use ferro_global_hotkey_dylib::gvl;

/// The channel the forwarding handler sends to, and the Ruby handler
/// thread reads.
static HANDLER: LazyLock<(Sender<GlobalHotKeyEvent>, Receiver<GlobalHotKeyEvent>)> =
    LazyLock::new(unbounded);

/// Whether a Ruby handler thread still reads `HANDLER`. Once it ends,
/// events are dropped instead of kept where nobody reads them.
static HANDLER_OPEN: AtomicBool = AtomicBool::new(true);

/// An event as Ruby builds it: its id and its state's variant name.
type Event = (u32, Symbol);

/// `found` as Ruby builds it, read under `catch_unwind`.
fn event(ruby: &Ruby, found: GlobalHotKeyEvent) -> Result<Event, Failure> {
    let (id, state) = guarded(|| Ok((found.id(), format!("{:?}", found.state()))))?;
    Ok((id, ruby.to_symbol(state)))
}

/// global-hotkey's channel (`src/lib.rs:108-110`), which global-hotkey
/// makes on the first call.
fn channel(ruby: &Ruby) -> Result<&'static Receiver<GlobalHotKeyEvent>, Error> {
    shielded(ruby, || Ok(GlobalHotKeyEvent::receiver()))
}

/// crossbeam's `Display` text for the error class at `path` under
/// `GlobalHotKeyEventReceiver` (crossbeam-channel 0.5.17
/// `src/err.rs:282-333`), or `None` for any other path.
pub fn receive_error_text(ruby: &Ruby, path: RString) -> Result<Option<String>, Error> {
    let path = path.to_string()?;
    shielded(ruby, || Ok(error_text(&path)))
}

/// The `Display` text of `TryRecvError::from(RecvError)` for `"try_recv"`
/// (`src/err.rs:301-307`), or of `RecvTimeoutError::from(RecvError)` for
/// `"recv_timeout"` (`src/err.rs:338-344`); `None` for anything else.
pub fn recv_error_into(ruby: &Ruby, target: RString) -> Result<Option<String>, Error> {
    let target = target.to_string()?;
    shielded(ruby, || Ok(converted_text(&target)))
}

/// crossbeam's `Receiver::try_recv` (crossbeam-channel 0.5.17
/// `src/channel.rs:765`) on global-hotkey's channel.
pub fn receiver_try_recv(ruby: &Ruby) -> RArray {
    let received = guarded(|| match GlobalHotKeyEvent::receiver().try_recv() {
        Ok(found) => Ok(found),
        Err(TryRecvError::Empty) => {
            Err(receive_failure("TryRecvError::Empty", &TryRecvError::Empty))
        }
        Err(TryRecvError::Disconnected) => Err(receive_failure(
            "TryRecvError::Disconnected",
            &TryRecvError::Disconnected,
        )),
    });
    settle(ruby, received.and_then(|found| event(ruby, found)))
}

/// The deadline for a timeout of `seconds`, `None` for one too long for an
/// `Instant` to hold, as crossbeam's `recv_timeout` waits forever then
/// (`src/channel.rs:884-889`). A negative or NaN timeout raises
/// `ArgumentError` with Rust's text, where `Duration::from_secs_f64`
/// would panic.
fn deadline(ruby: &Ruby, seconds: f64) -> Result<Option<Instant>, Error> {
    let timeout =
        timeout(seconds).map_err(|reason| Error::new(ruby.exception_arg_error(), reason))?;
    Ok(Instant::now().checked_add(timeout))
}

/// The tagged result of a wait on `receiver`.
fn waited(
    ruby: &Ruby,
    outcome: std::thread::Result<Received<GlobalHotKeyEvent>>,
    timed: bool,
) -> RArray {
    let received = outcome
        .map_err(|payload| panicked(&panic_of(&payload)))
        .and_then(|received| {
            guarded(|| match received {
                Received::Message(found) => Ok(found),
                Received::Timeout => Err(receive_failure(
                    "RecvTimeoutError::Timeout",
                    &RecvTimeoutError::Timeout,
                )),
                Received::Disconnected if timed => Err(receive_failure(
                    "RecvTimeoutError::Disconnected",
                    &RecvTimeoutError::Disconnected,
                )),
                Received::Disconnected => Err(receive_failure("RecvError", &RecvError)),
            })
        });
    settle(ruby, received.and_then(|found| event(ruby, found)))
}

/// crossbeam's `recv` (`src/channel.rs:818`), or `recv_timeout`
/// (`:884`) when `seconds` is given, with the GVL released.
pub fn receiver_recv(ruby: &Ruby, seconds: Option<f64>) -> Result<RArray, Error> {
    let deadline = match seconds {
        Some(seconds) => deadline(ruby, seconds)?,
        None => None,
    };
    let outcome = gvl::recv(ruby, channel(ruby)?, deadline)?;
    Ok(waited(ruby, outcome, seconds.is_some()))
}

/// crossbeam's `recv_deadline` (`src/channel.rs:932`) for a deadline
/// `remaining` seconds from now, with the GVL released.
pub fn receiver_recv_deadline(ruby: &Ruby, remaining: f64) -> Result<RArray, Error> {
    let deadline = instant_after(Instant::now(), remaining)
        .map_err(|reason| Error::new(ruby.exception_range_error(), reason))?;
    let outcome = gvl::recv(ruby, channel(ruby)?, Some(deadline))?;
    Ok(waited(ruby, outcome, true))
}

/// crossbeam's `len` (`src/channel.rs:1025`).
pub fn receiver_len(ruby: &Ruby) -> Result<usize, Error> {
    shielded(ruby, || Ok(GlobalHotKeyEvent::receiver().len()))
}

/// crossbeam's `is_empty` (`src/channel.rs:974`).
pub fn receiver_is_empty(ruby: &Ruby) -> Result<bool, Error> {
    shielded(ruby, || Ok(GlobalHotKeyEvent::receiver().is_empty()))
}

/// crossbeam's `is_full` (`src/channel.rs:1000`).
pub fn receiver_is_full(ruby: &Ruby) -> Result<bool, Error> {
    shielded(ruby, || Ok(GlobalHotKeyEvent::receiver().is_full()))
}

/// crossbeam's `capacity` (`src/channel.rs:1052`): `None`, as the channel
/// is unbounded.
pub fn receiver_capacity(ruby: &Ruby) -> Result<Option<usize>, Error> {
    shielded(ruby, || Ok(GlobalHotKeyEvent::receiver().capacity()))
}

/// `GlobalHotKeyEvent::set_event_handler` (`src/lib.rs:112-124`): with
/// `forward`, a handler that sends each event to `HANDLER` while a Ruby
/// thread reads it; without, `None`.
///
/// Answers whether global-hotkey kept a handler. It keeps the first choice
/// of the process, whichever gem's extension made it, and drops a later
/// handler without a word, and with it the handler's share of `kept`.
pub fn set_event_handler(ruby: &Ruby, forward: bool) -> Result<bool, Error> {
    shielded(ruby, || {
        let kept = Arc::new(());
        let handler = forward.then(|| {
            let held = Arc::clone(&kept);
            move |found| {
                let _ = &held;
                forward_event(found);
            }
        });
        GlobalHotKeyEvent::set_event_handler(handler);
        Ok(Arc::strong_count(&kept) > 1)
    })
}

/// The next event the handler forwarded, waiting with the GVL released.
pub fn handler_recv(ruby: &Ruby) -> Result<RArray, Error> {
    let handler = shielded(ruby, || Ok(&HANDLER.1))?;
    let outcome = gvl::recv(ruby, handler, None)?;
    Ok(waited(ruby, outcome, false))
}

/// Stops forwarding, and drops what was forwarded, once the Ruby handler
/// thread ends.
pub fn handler_close(ruby: &Ruby) -> Result<(), Error> {
    HANDLER_OPEN.store(false, Ordering::Release);
    shielded(ruby, || {
        HANDLER.1.try_iter().for_each(drop);
        Ok(())
    })
}

/// The handler `set_event_handler` installs: sends `found` to `HANDLER`
/// while a Ruby thread reads it, and drops it after. global-hotkey calls
/// it on its own thread, or from a Carbon callback on macOS, where a panic
/// would abort the process, so the send runs under `catch_unwind` and a
/// panic drops the event.
fn forward_event(found: GlobalHotKeyEvent) {
    if HANDLER_OPEN.load(Ordering::Acquire) {
        let _ = capture(|| HANDLER.0.send(found));
    }
}

/// The `HotKeyState` named `name` (`src/lib.rs:63-71`); `TypeError` for
/// any other name.
fn state(ruby: &Ruby, name: Symbol) -> Result<HotKeyState, Error> {
    match &*name.name()? {
        "Pressed" => Ok(HotKeyState::Pressed),
        "Released" => Ok(HotKeyState::Released),
        other => Err(Error::new(
            ruby.exception_type_error(),
            format!("no HotKeyState named {other}"),
        )),
    }
}

/// The `Debug` global-hotkey derives for the `HotKeyState` named `name`
/// (`src/lib.rs:63`): the variant's name.
pub fn state_debug(ruby: &Ruby, name: Symbol) -> Result<String, Error> {
    let state = state(ruby, name)?;
    shielded(ruby, || Ok(format!("{state:?}")))
}

/// The `Debug` global-hotkey derives for the event literal
/// `GlobalHotKeyEvent { id, state }` (`src/lib.rs:74-81`).
pub fn event_debug(ruby: &Ruby, id: u32, name: Symbol) -> Result<String, Error> {
    let state = state(ruby, name)?;
    shielded(ruby, || {
        Ok(format!("{:?}", GlobalHotKeyEvent { id, state }))
    })
}

/// crossbeam's `Debug` for the receiver (`src/channel.rs:1189-1193`).
pub fn receiver_debug(ruby: &Ruby) -> Result<String, Error> {
    shielded(ruby, || Ok(format!("{:?}", GlobalHotKeyEvent::receiver())))
}

/// crossbeam's `Debug` for the receiver's iterator `kind` names:
/// `Iter { .. }` for `iter`, `TryIter { .. }` for `try_iter`, and
/// `IntoIter { .. }` for `into_iter`, a receiver's `IntoIterator`
/// (`src/channel.rs:1255-1259`, `:1305-1309`, `:1353-1357`). `TypeError` for
/// any other kind.
pub fn receiver_iter_debug(ruby: &Ruby, kind: Symbol) -> Result<String, Error> {
    let kind = kind.name()?;
    shielded(ruby, || {
        iter_debug(&kind).ok_or_else(|| {
            Error::new(
                ruby.exception_type_error(),
                format!("no receiver iterator named {kind}"),
            )
        })
    })
}

/// Test hooks, built only with the `test-hooks` feature (`Cargo.toml`).
#[cfg(feature = "test-hooks")]
pub mod hooks {
    use ferro_global_hotkey_dylib::global_hotkey::GlobalHotKeyEvent;
    use magnus::{Error, Ruby, Symbol};

    /// Hands the event `{ id, state }` to the handler `set_event_handler`
    /// installs, as global-hotkey does when a key is pressed
    /// (`src/lib.rs:126-132`), so a test drives the handler thread with no
    /// key press.
    pub fn handler_forward(ruby: &Ruby, id: u32, name: Symbol) -> Result<(), Error> {
        let state = super::state(ruby, name)?;
        super::forward_event(GlobalHotKeyEvent { id, state });
        Ok(())
    }

    /// Installs, as global-hotkey's handler, a Rust closure that panics for
    /// each event in state `name`, as a Rust caller's handler can
    /// (`src/lib.rs:112-124`). It runs no `catch_unwind`, which the
    /// forwarding handler does, so a test sees what the crate does with a
    /// handler that panics.
    pub fn handler_panic_on(ruby: &Ruby, name: Symbol) -> Result<(), Error> {
        let panicking = super::state(ruby, name)?;
        GlobalHotKeyEvent::set_event_handler(Some(move |event: GlobalHotKeyEvent| {
            assert!(
                event.state != panicking,
                "a handler panicked on {panicking:?}"
            );
        }));
        Ok(())
    }

    /// How many forwarded events wait for the Ruby handler thread: none
    /// once it has ended, since `handler_close` stops forwarding.
    pub fn handler_pending() -> usize {
        super::HANDLER.1.len()
    }
}
