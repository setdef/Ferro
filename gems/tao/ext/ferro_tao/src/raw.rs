// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0

//! tao's events and control flows as the tagged Arrays the gem's Ruby
//! reads and writes: a variant's name as a Symbol, then its fields in
//! order, so `[:WaitUntil, offset]` is `ControlFlow::WaitUntil(instant)`.
//! Each kind has one length, with a variant's unused places `0`, `nil`,
//! or `false`, so the Ruby that reads them is typed without unions of
//! tuples.
//!
//! An `Instant` crosses as a signed count of nanoseconds from an `Instant`
//! of now that each side takes for itself, as ferro-time's do
//! (`gems/time/ext/ferro_time/src/extension.rs`, `instant_at`): Rust's
//! `Instant` has no reading Ruby can take, and Ruby's monotonic clock has
//! none Rust can.

use std::time::{Duration, Instant};

use magnus::{prelude::*, Error, RArray, Ruby, Symbol, Value};
use tao::event::{Event, StartCause};
use tao::event_loop::ControlFlow;

use crate::event_loop::UserEvent;

/// std's panic text for an `Instant` past its range, which `Instant + Duration`
/// panics with (library/std/src/time.rs, `impl Add<Duration> for Instant`).
const INSTANT_ADDING: &str = "overflow when adding duration to instant";

/// std's panic text for an `Instant` before its range.
const INSTANT_SUBTRACTING: &str = "overflow when subtracting duration from instant";

/// `instant` as nanoseconds from `now`, saturating at `i128`'s range,
/// which no two `Instant`s are apart.
fn offset(instant: Instant, now: Instant) -> i128 {
    let nanos = |span: Duration| i128::try_from(span.as_nanos()).unwrap_or(i128::MAX);
    instant
        .checked_duration_since(now)
        .map_or_else(|| -nanos(now.duration_since(instant)), nanos)
}

/// The `Instant` `offset` nanoseconds from `now`, or `RangeError` with
/// std's words where `Instant` cannot hold it.
fn instant(ruby: &Ruby, now: Instant, offset: i128) -> Result<Instant, Error> {
    let whole = offset.unsigned_abs();
    let span = u64::try_from(whole / 1_000_000_000)
        .ok()
        .and_then(|seconds| {
            u32::try_from(whole % 1_000_000_000)
                .ok()
                .map(|rest| Duration::new(seconds, rest))
        });
    let moved = if offset >= 0 {
        span.and_then(|span| now.checked_add(span))
            .ok_or(INSTANT_ADDING)
    } else {
        span.and_then(|span| now.checked_sub(span))
            .ok_or(INSTANT_SUBTRACTING)
    };
    moved.map_err(|message| Error::new(ruby.exception_range_error(), message))
}

/// A tagged Array of `name` and `fields`.
fn tagged(ruby: &Ruby, name: &str, fields: &[Value]) -> Value {
    let array = ruby.ary_new_capa(fields.len() + 1);
    // Pushing onto a new Array of our own cannot fail: it is not frozen.
    let _ = array.push(ruby.to_symbol(name));
    for field in fields {
        let _ = array.push(*field);
    }
    array.as_value()
}

/// A `StartCause` (tao 0.38.0 `src/event.rs:281-307`), with tao's `Debug`
/// text last. Its struct variants are `#[non_exhaustive]`, so nothing
/// outside tao can build one again to format it later.
pub fn start_cause(ruby: &Ruby, cause: StartCause, now: Instant) -> Value {
    let debug = ruby.str_new(&format!("{cause:?}")).as_value();
    let zero = ruby.into_value(0);
    let nil = ruby.qnil().as_value();
    match cause {
        StartCause::ResumeTimeReached {
            start,
            requested_resume,
            ..
        } => tagged(
            ruby,
            "ResumeTimeReached",
            &[
                ruby.into_value(offset(start, now)),
                ruby.into_value(offset(requested_resume, now)),
                debug,
            ],
        ),
        StartCause::WaitCancelled {
            start,
            requested_resume,
            ..
        } => tagged(
            ruby,
            "WaitCancelled",
            &[
                ruby.into_value(offset(start, now)),
                ruby.into_value(requested_resume.map(|resume| offset(resume, now))),
                debug,
            ],
        ),
        StartCause::Poll => tagged(ruby, "Poll", &[zero, nil, debug]),
        StartCause::Init => tagged(ruby, "Init", &[zero, nil, debug]),
        _ => tagged(ruby, "Unknown", &[zero, nil, debug]),
    }
}

/// The name of an `Event` variant no Ruby class stands for yet.
const fn unbound(event: &Event<'_, UserEvent>) -> &'static str {
    match event {
        Event::WindowEvent { .. } => "WindowEvent",
        Event::DeviceEvent { .. } => "DeviceEvent",
        Event::RedrawRequested(_) => "RedrawRequested",
        Event::Opened { .. } => "Opened",
        _ => "this",
    }
}

/// An `Event` (tao 0.38.0 `src/event.rs:52-171`), or `NotImplementedError`
/// for a variant the gem does not bind yet.
pub fn event(ruby: &Ruby, event: &Event<'_, UserEvent>, now: Instant) -> Result<Value, Error> {
    let nil = ruby.qnil().as_value();
    let no = ruby.qfalse().as_value();
    Ok(match event {
        Event::NewEvents(cause) => tagged(ruby, "NewEvents", &[start_cause(ruby, *cause, now), no]),
        Event::UserEvent(()) => tagged(ruby, "UserEvent", &[nil, no]),
        Event::MainEventsCleared => tagged(ruby, "MainEventsCleared", &[nil, no]),
        Event::RedrawEventsCleared => tagged(ruby, "RedrawEventsCleared", &[nil, no]),
        Event::LoopDestroyed => tagged(ruby, "LoopDestroyed", &[nil, no]),
        Event::Reopen {
            has_visible_windows,
            ..
        } => tagged(
            ruby,
            "Reopen",
            &[nil, ruby.into_value(*has_visible_windows)],
        ),
        other => {
            return Err(Error::new(
                ruby.exception_not_imp_error(),
                format!(
                    "ferro-tao does not bind tao's Event::{} yet",
                    unbound(other)
                ),
            ))
        }
    })
}

/// A `ControlFlow` (tao 0.38.0 `src/event_loop.rs:143-178`).
pub fn control_flow(ruby: &Ruby, flow: ControlFlow, now: Instant) -> Value {
    match flow {
        ControlFlow::Poll => tagged(ruby, "Poll", &[ruby.into_value(0)]),
        ControlFlow::Wait => tagged(ruby, "Wait", &[ruby.into_value(0)]),
        ControlFlow::WaitUntil(deadline) => {
            tagged(ruby, "WaitUntil", &[ruby.into_value(offset(deadline, now))])
        }
        ControlFlow::ExitWithCode(code) => tagged(ruby, "ExitWithCode", &[ruby.into_value(code)]),
        other => tagged(ruby, &format!("{other:?}"), &[ruby.into_value(0)]),
    }
}

/// The variant name and fields of a tagged Array.
fn untag(value: Value) -> Result<(String, RArray), Error> {
    let array = RArray::try_convert(value)?;
    let name: Symbol = array.entry(0)?;
    Ok((name.name()?.into_owned(), array))
}

/// The `ControlFlow` a tagged Array stands for.
pub fn control_flow_from(ruby: &Ruby, value: Value, now: Instant) -> Result<ControlFlow, Error> {
    let (name, array) = untag(value)?;
    match name.as_str() {
        "Poll" => Ok(ControlFlow::Poll),
        "Wait" => Ok(ControlFlow::Wait),
        "WaitUntil" => Ok(ControlFlow::WaitUntil(instant(ruby, now, array.entry(1)?)?)),
        "ExitWithCode" => Ok(ControlFlow::ExitWithCode(array.entry(1)?)),
        other => Err(Error::new(
            ruby.exception_arg_error(),
            format!("no ControlFlow variant {other}"),
        )),
    }
}

/// `Native.control_flow_debug`: tao's `Debug` text of a `ControlFlow`.
fn control_flow_debug(ruby: &Ruby, value: Value) -> Result<String, Error> {
    Ok(format!(
        "{:?}",
        control_flow_from(ruby, value, Instant::now())?
    ))
}

/// Defines the native functions over tagged Arrays.
pub fn define(native: magnus::RModule) -> Result<(), Error> {
    native.define_singleton_method(
        "control_flow_debug",
        magnus::function!(control_flow_debug, 1),
    )?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::{offset, INSTANT_ADDING};
    use std::time::{Duration, Instant};

    #[test]
    fn an_offset_is_signed_nanoseconds_from_now() {
        let now = Instant::now();
        assert_eq!(offset(now + Duration::from_nanos(1_500), now), 1_500);
        assert_eq!(offset(now, now + Duration::from_millis(2)), -2_000_000);
    }

    #[test]
    fn the_overflow_text_is_stds() {
        let panic = std::panic::catch_unwind(|| Instant::now() + Duration::MAX)
            .expect_err("std panics past Instant's range");
        let message = panic
            .downcast_ref::<&str>()
            .map(|text| (*text).to_owned())
            .or_else(|| panic.downcast_ref::<String>().cloned())
            .unwrap();
        assert_eq!(message, INSTANT_ADDING);
    }
}
