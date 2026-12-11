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
use std::sync::LazyLock;
use std::time::{Duration, Instant};

use crossbeam_channel::{unbounded, Receiver, RecvError, RecvTimeoutError, Sender, TryRecvError};
use global_hotkey::{GlobalHotKeyEvent, HotKeyState};
use magnus::{Error, RArray, RString, Ruby, Symbol};

use crate::error::{panicked, settle, Failure};
use crate::gvl::{self, Received};
use crate::{capture, guarded, panic_of, shielded};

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

/// The class under `GlobalHotKeyEventReceiver` for one of crossbeam's
/// receive errors, with crossbeam's `Display` text.
fn receive_failure(class: &str, message: &impl ToString) -> Failure {
    Failure::new(
        format!("GlobalHotKeyEventReceiver::{class}"),
        message.to_string(),
    )
}

/// crossbeam's `Display` text for the error class at `path` under
/// `GlobalHotKeyEventReceiver` (crossbeam-channel 0.5.17
/// `src/err.rs:282-333`), or `None` for any other path.
pub fn receive_error_text(ruby: &Ruby, path: RString) -> Result<Option<String>, Error> {
    let path = path.to_string()?;
    shielded(ruby, || Ok(error_text(&path)))
}

/// `receive_error_text` for a Rust string.
fn error_text(path: &str) -> Option<String> {
    Some(match path {
        "RecvError" => RecvError.to_string(),
        "TryRecvError::Empty" => TryRecvError::Empty.to_string(),
        "TryRecvError::Disconnected" => TryRecvError::Disconnected.to_string(),
        "RecvTimeoutError::Timeout" => RecvTimeoutError::Timeout.to_string(),
        "RecvTimeoutError::Disconnected" => RecvTimeoutError::Disconnected.to_string(),
        _ => return None,
    })
}

/// The `Display` text of `TryRecvError::from(RecvError)` for `"try_recv"`
/// (`src/err.rs:301-307`), or of `RecvTimeoutError::from(RecvError)` for
/// `"recv_timeout"` (`src/err.rs:338-344`); `None` for anything else.
pub fn recv_error_into(ruby: &Ruby, target: RString) -> Result<Option<String>, Error> {
    let target = target.to_string()?;
    shielded(ruby, || Ok(converted_text(&target)))
}

/// `recv_error_into` for a Rust string.
fn converted_text(target: &str) -> Option<String> {
    match target {
        "try_recv" => Some(TryRecvError::from(RecvError).to_string()),
        "recv_timeout" => Some(RecvTimeoutError::from(RecvError).to_string()),
        _ => None,
    }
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

/// The `Duration` of `seconds`, or the text `Duration::from_secs_f64`
/// panics with for it (`a_bad_timeout_has_the_panics_text` pins it).
fn timeout(seconds: f64) -> Result<Duration, String> {
    Duration::try_from_secs_f64(seconds).map_err(|reason| reason.to_string())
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

/// The point `remaining` seconds after `now`, as a deadline for
/// `recv_deadline`. A negative count is a deadline already past. A NaN or
/// infinite count, or one past the clock's range, fails with the message
/// Rust gives for it (core
/// `Duration::try_from_secs_f64`, std `Instant + Duration`), since no
/// `Instant` stands for it.
fn instant_after(now: Instant, remaining: f64) -> Result<Instant, String> {
    let remaining = if remaining < 0.0 { 0.0 } else { remaining };
    let duration = Duration::try_from_secs_f64(remaining).map_err(|reason| reason.to_string())?;
    now.checked_add(duration)
        .ok_or_else(|| "overflow when adding duration to instant".to_owned())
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
pub fn set_event_handler(ruby: &Ruby, forward: bool) -> Result<(), Error> {
    shielded(ruby, || {
        if forward {
            GlobalHotKeyEvent::set_event_handler(Some(forward_event));
        } else {
            GlobalHotKeyEvent::set_event_handler(None::<fn(GlobalHotKeyEvent)>);
        }
        Ok(())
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

/// `receiver_iter_debug` for a Rust string, formatting the real iterator.
fn iter_debug(kind: &str) -> Option<String> {
    let receiver = GlobalHotKeyEvent::receiver();
    Some(match kind {
        "iter" => format!("{:?}", receiver.iter()),
        "try_iter" => format!("{:?}", receiver.try_iter()),
        "into_iter" => format!("{:?}", receiver.clone().into_iter()),
        _ => return None,
    })
}

/// Test hooks, built only with the `test-hooks` feature (`Cargo.toml`).
#[cfg(feature = "test-hooks")]
pub mod hooks {
    use global_hotkey::GlobalHotKeyEvent;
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

#[cfg(test)]
mod tests {
    use super::{converted_text, error_text, instant_after, iter_debug, timeout};
    use std::time::{Duration, Instant};

    #[test]
    fn a_deadline_is_the_remaining_seconds_after_now() {
        let now = Instant::now();
        assert_eq!(
            instant_after(now, 1.5),
            Ok(now + Duration::from_millis(1500))
        );
        assert_eq!(instant_after(now, 0.0), Ok(now));
    }

    #[test]
    fn a_deadline_already_past_is_now() {
        let now = Instant::now();
        assert_eq!(instant_after(now, -3.0), Ok(now));
        assert_eq!(instant_after(now, -0.0), Ok(now));
    }

    /// A deadline `Instant + Duration::from_secs_f64` would panic on is
    /// refused with the text of that panic, which the real panic gives
    /// here.
    #[test]
    fn a_deadline_no_instant_holds_has_the_panics_text() {
        let now = Instant::now();
        for seconds in [f64::NAN, f64::INFINITY, 1e300] {
            let panic = std::panic::catch_unwind(|| now + Duration::from_secs_f64(seconds))
                .expect_err("the sum panics");
            let text = panic
                .downcast_ref::<String>()
                .cloned()
                .or_else(|| panic.downcast_ref::<&str>().map(|text| (*text).to_owned()));
            assert_eq!(instant_after(now, seconds).err(), text);
        }
        // How far an Instant reaches is the platform's: Unix keeps signed
        // seconds, so 1e19 overflows there.
        #[cfg(unix)]
        assert_eq!(
            instant_after(now, 1.0e19).err().as_deref(),
            Some("overflow when adding duration to instant")
        );
    }

    /// A timeout `Duration::from_secs_f64` would panic on is refused with
    /// the text of that panic, which the real panic gives here.
    #[test]
    fn a_bad_timeout_has_the_panics_text() {
        for seconds in [-1.0, f64::NAN, 1e20] {
            let panic = std::panic::catch_unwind(|| Duration::from_secs_f64(seconds))
                .expect_err("from_secs_f64 panics");
            let text = panic
                .downcast_ref::<String>()
                .cloned()
                .or_else(|| panic.downcast_ref::<&str>().map(|text| (*text).to_owned()));
            assert_eq!(timeout(seconds).err(), text);
        }
        assert_eq!(
            timeout(-1.0).err().as_deref(),
            Some("cannot convert float seconds to Duration: value is negative")
        );
        assert_eq!(timeout(1.5), Ok(Duration::from_millis(1500)));
    }

    #[test]
    fn a_states_and_an_events_debug_are_global_hotkeys() {
        use global_hotkey::{GlobalHotKeyEvent, HotKeyState};
        assert_eq!(format!("{:?}", HotKeyState::Released), "Released");
        let event = GlobalHotKeyEvent {
            id: 7,
            state: HotKeyState::Pressed,
        };
        assert_eq!(
            format!("{event:?}"),
            "GlobalHotKeyEvent { id: 7, state: Pressed }"
        );
        assert_eq!(
            format!("{:?}", GlobalHotKeyEvent::receiver()),
            "Receiver { .. }"
        );
    }

    #[test]
    fn each_receiver_iterator_has_crossbeams_debug_text() {
        assert_eq!(iter_debug("iter").as_deref(), Some("Iter { .. }"));
        assert_eq!(iter_debug("try_iter").as_deref(), Some("TryIter { .. }"));
        assert_eq!(iter_debug("into_iter").as_deref(), Some("IntoIter { .. }"));
        assert_eq!(iter_debug("recv"), None);
    }

    #[test]
    fn each_receive_error_has_crossbeams_display_text() {
        let texts = [
            (
                "RecvError",
                "receiving on an empty and disconnected channel",
            ),
            ("TryRecvError::Empty", "receiving on an empty channel"),
            (
                "TryRecvError::Disconnected",
                "receiving on an empty and disconnected channel",
            ),
            (
                "RecvTimeoutError::Timeout",
                "timed out waiting on receive operation",
            ),
            (
                "RecvTimeoutError::Disconnected",
                "channel is empty and disconnected",
            ),
        ];
        for (path, text) in texts {
            assert_eq!(error_text(path).as_deref(), Some(text));
        }
        assert_eq!(error_text("Nope"), None);
    }

    #[test]
    fn a_recv_error_converts_to_a_disconnected_with_crossbeams_text() {
        assert_eq!(
            converted_text("try_recv").as_deref(),
            Some("receiving on an empty and disconnected channel")
        );
        assert_eq!(
            converted_text("recv_timeout").as_deref(),
            Some("channel is empty and disconnected")
        );
        assert_eq!(converted_text("recv"), None);
    }
}
