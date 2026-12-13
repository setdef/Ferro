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
use tao::event::{
    DeviceEvent, DeviceId, ElementState, Event, MouseScrollDelta, RawKeyEvent, StartCause,
};
use tao::event_loop::ControlFlow;

use crate::device::NativeDeviceId;
use crate::event_loop::UserEvent;
use crate::keyboard;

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
        StartCause::Poll => tagged(ruby, "Poll", &[zero, nil, nil, debug]),
        StartCause::Init => tagged(ruby, "Init", &[zero, nil, nil, debug]),
        _ => tagged(ruby, "Unknown", &[zero, nil, nil, debug]),
    }
}

/// The name of an `Event` variant no Ruby class stands for yet.
const fn unbound(event: &Event<'_, UserEvent>) -> &'static str {
    match event {
        Event::WindowEvent { .. } => "WindowEvent",
        Event::RedrawRequested(_) => "RedrawRequested",
        Event::Opened { .. } => "Opened",
        _ => "this",
    }
}

/// `NotImplementedError` for an item of tao's the gem does not bind yet.
fn not_bound(ruby: &Ruby, item: &str) -> Error {
    Error::new(
        ruby.exception_not_imp_error(),
        format!("ferro-tao does not bind tao's {item} yet"),
    )
}

/// A `MouseScrollDelta` (tao 0.38.0 `src/event.rs:1005-1023`), as its
/// variant's name and its two amounts, or `NotImplementedError` for a
/// variant a later tao adds, since the enum is `#[non_exhaustive]`.
fn mouse_scroll_delta(ruby: &Ruby, delta: MouseScrollDelta) -> Result<Value, Error> {
    match delta {
        MouseScrollDelta::LineDelta(x, y) => Ok(tagged(
            ruby,
            "LineDelta",
            &[ruby.into_value(x), ruby.into_value(y)],
        )),
        MouseScrollDelta::PixelDelta(position) => Ok(tagged(
            ruby,
            "PixelDelta",
            &[ruby.into_value(position.x), ruby.into_value(position.y)],
        )),
        _ => Err(not_bound(ruby, "MouseScrollDelta variant")),
    }
}

/// `Native.f32`: `value` rounded to an `f32`, as magnus converts a Float
/// to one (magnus 0.9.4 `src/try_convert.rs:181-186`), and widened back.
const fn f32_of(value: f32) -> f32 {
    value
}

/// `Native.u16`: `value` as a `u16`, converted by magnus, which raises
/// `RangeError` outside it: `MouseButton::Other`'s field (tao 0.38.0
/// `src/event.rs:998-1003`).
const fn u16_of(value: u16) -> u16 {
    value
}

/// `Native.line_delta_debug`: tao's derived `Debug` text of
/// `MouseScrollDelta::LineDelta(x, y)`, which prints each `f32` as Rust
/// does.
fn line_delta_debug(x: f32, y: f32) -> String {
    format!("{:?}", MouseScrollDelta::LineDelta(x, y))
}

/// An `ElementState` (tao 0.38.0 `src/event.rs:985-992`), as its
/// variant's name.
fn element_state(ruby: &Ruby, state: ElementState) -> Value {
    ruby.to_symbol(format!("{state:?}")).as_value()
}

/// A `DeviceEvent` (tao 0.38.0 `src/event.rs:718-770`): its name, two
/// Floats, an Integer, an `ElementState`, a `char`, a `RawKeyEvent` as its
/// `KeyCode` and `ElementState`, and tao's `Debug` text, or
/// `NotImplementedError` for a variant the gem does not bind yet.
/// The struct variants are `#[non_exhaustive]`, so nothing outside tao can
/// build one again to format it later.
fn device_event(ruby: &Ruby, event: &DeviceEvent) -> Result<Value, Error> {
    let float = |value: f64| ruby.into_value(value);
    let zero = float(0.0);
    let none = ruby.into_value(0_u32);
    let nil = ruby.qnil().as_value();
    let debug = ruby.str_new(&format!("{event:?}")).as_value();
    let (name, fields) = match event {
        DeviceEvent::Added => ("Added", [zero, zero, none, nil, nil, nil, debug, nil]),
        DeviceEvent::Removed => ("Removed", [zero, zero, none, nil, nil, nil, debug, nil]),
        DeviceEvent::MouseMotion { delta: (x, y), .. } => (
            "MouseMotion",
            [float(*x), float(*y), none, nil, nil, nil, debug, nil],
        ),
        DeviceEvent::Motion { axis, value, .. } => (
            "Motion",
            [
                float(*value),
                zero,
                ruby.into_value(*axis),
                nil,
                nil,
                nil,
                debug,
                nil,
            ],
        ),
        DeviceEvent::Button { button, state, .. } => (
            "Button",
            [
                zero,
                zero,
                ruby.into_value(*button),
                element_state(ruby, *state),
                nil,
                nil,
                debug,
                nil,
            ],
        ),
        DeviceEvent::Text { codepoint, .. } => (
            "Text",
            [
                zero,
                zero,
                none,
                nil,
                ruby.str_new(&codepoint.to_string()).as_value(),
                nil,
                debug,
                nil,
            ],
        ),
        DeviceEvent::MouseWheel { delta, .. } => (
            "MouseWheel",
            [
                zero,
                zero,
                none,
                nil,
                nil,
                nil,
                debug,
                mouse_scroll_delta(ruby, *delta)?,
            ],
        ),
        DeviceEvent::Key(RawKeyEvent {
            physical_key,
            state,
        }) => {
            let key = ruby.ary_new_capa(2);
            // Pushing onto a new Array of our own cannot fail: it is not frozen.
            let _ = key.push(keyboard::key_code(ruby, *physical_key)?);
            let _ = key.push(element_state(ruby, *state));
            (
                "Key",
                [zero, zero, none, nil, nil, key.as_value(), debug, nil],
            )
        }
        _ => return Err(not_bound(ruby, "DeviceEvent variant")),
    };
    Ok(tagged(ruby, name, &fields))
}

/// An `Event::DeviceEvent`'s device id, event, and tao's `Debug` text of
/// the whole event.
fn device(
    ruby: &Ruby,
    whole: &Event<'_, UserEvent>,
    device_id: DeviceId,
    event: &DeviceEvent,
) -> Result<Value, Error> {
    let array = ruby.ary_new_capa(3);
    // Pushing onto a new Array of our own cannot fail: it is not frozen.
    let _ = array.push(ruby.into_value(NativeDeviceId(device_id)));
    let _ = array.push(device_event(ruby, event)?);
    let _ = array.push(ruby.str_new(&format!("{whole:?}")));
    Ok(array.as_value())
}

/// An `Event` (tao 0.38.0 `src/event.rs:52-171`), or `NotImplementedError`
/// for a variant the gem does not bind yet.
pub fn event(ruby: &Ruby, event: &Event<'_, UserEvent>, now: Instant) -> Result<Value, Error> {
    let nil = ruby.qnil().as_value();
    let no = ruby.qfalse().as_value();
    Ok(match event {
        Event::NewEvents(cause) => tagged(
            ruby,
            "NewEvents",
            &[start_cause(ruby, *cause, now), no, nil],
        ),
        Event::UserEvent(()) => tagged(ruby, "UserEvent", &[nil, no, nil]),
        Event::MainEventsCleared => tagged(ruby, "MainEventsCleared", &[nil, no, nil]),
        Event::RedrawEventsCleared => tagged(ruby, "RedrawEventsCleared", &[nil, no, nil]),
        Event::LoopDestroyed => tagged(ruby, "LoopDestroyed", &[nil, no, nil]),
        Event::Reopen {
            has_visible_windows,
            ..
        } => tagged(
            ruby,
            "Reopen",
            &[nil, ruby.into_value(*has_visible_windows), nil],
        ),
        Event::DeviceEvent {
            device_id,
            event: device_event,
            ..
        } => tagged(
            ruby,
            "DeviceEvent",
            &[nil, no, device(ruby, event, *device_id, device_event)?],
        ),
        other => return Err(not_bound(ruby, &format!("Event::{}", unbound(other)))),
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
    native.define_singleton_method("f32", magnus::function!(f32_of, 1))?;
    native.define_singleton_method("u16", magnus::function!(u16_of, 1))?;
    native.define_singleton_method("line_delta_debug", magnus::function!(line_delta_debug, 2))?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::{line_delta_debug, offset, INSTANT_ADDING};

    /// The texts `lib/ferro/tao/mouse_button.rb` and `touch_phase.rb`
    /// build in Ruby are tao's derived `Debug`.
    #[test]
    fn the_button_and_phase_texts_are_taos() {
        use tao::event::{MouseButton, TouchPhase};
        assert_eq!(format!("{:?}", MouseButton::Other(4)), "Other(4)");
        assert_eq!(format!("{:?}", MouseButton::Middle), "Middle");
        assert_eq!(format!("{:?}", TouchPhase::Cancelled), "Cancelled");
    }

    /// The texts `lib/ferro/tao/mouse_scroll_delta.rb` builds in Ruby, and
    /// the `f32` text `line_delta_debug` writes, are tao's.
    #[test]
    fn the_mouse_scroll_delta_texts_are_taos() {
        use tao::dpi::PhysicalPosition;
        use tao::event::MouseScrollDelta;
        assert_eq!(line_delta_debug(0.1, -1.0), "LineDelta(0.1, -1.0)");
        assert_eq!(
            format!(
                "{:?}",
                MouseScrollDelta::PixelDelta(PhysicalPosition::new(0.0, 12.5))
            ),
            "PixelDelta(PhysicalPosition { x: 0.0, y: 12.5 })"
        );
    }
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
