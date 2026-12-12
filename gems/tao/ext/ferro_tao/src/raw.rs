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
    DeviceEvent, DeviceId, ElementState, Event, RawKeyEvent, StartCause, WindowEvent,
};
use tao::event_loop::ControlFlow;
use tao::window::WindowId;

use crate::device::NativeDeviceId;
use crate::event_loop::UserEvent;
use crate::keyboard;
use crate::window::NativeWindowId;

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
        Event::Opened { .. } => "Opened",
        _ => "this",
    }
}

/// A variant's name, the start of its `Debug` text.
fn variant_name(debug: &str) -> &str {
    debug
        .split(|character: char| !character.is_alphanumeric())
        .next()
        .unwrap_or(debug)
}

/// `NotImplementedError` for an item of tao's the gem does not bind yet.
fn not_bound(ruby: &Ruby, item: &str) -> Error {
    Error::new(
        ruby.exception_not_imp_error(),
        format!("ferro-tao does not bind tao's {item} yet"),
    )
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
        DeviceEvent::Added => ("Added", [zero, zero, none, nil, nil, nil, debug]),
        DeviceEvent::Removed => ("Removed", [zero, zero, none, nil, nil, nil, debug]),
        DeviceEvent::MouseMotion { delta: (x, y), .. } => (
            "MouseMotion",
            [float(*x), float(*y), none, nil, nil, nil, debug],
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
            ],
        ),
        DeviceEvent::MouseWheel { .. } => return Err(not_bound(ruby, "DeviceEvent::MouseWheel")),
        DeviceEvent::Key(RawKeyEvent {
            physical_key,
            state,
        }) => {
            let key = ruby.ary_new_capa(2);
            // Pushing onto a new Array of our own cannot fail: it is not frozen.
            let _ = key.push(keyboard::key_code(ruby, *physical_key)?);
            let _ = key.push(element_state(ruby, *state));
            ("Key", [zero, zero, none, nil, nil, key.as_value(), debug])
        }
        _ => return Err(not_bound(ruby, "DeviceEvent variant")),
    };
    Ok(tagged(ruby, name, &fields))
}

/// A `WindowEvent` (tao 0.38.0 `src/event.rs:310-511`): its name, two
/// Integers, a flag, a device id, and tao's `Debug` text, or
/// `NotImplementedError` for a variant the gem does not bind yet.
fn window_event(ruby: &Ruby, event: &WindowEvent<'_>) -> Result<Value, Error> {
    let debug = format!("{event:?}");
    let zero = ruby.into_value(0);
    let nil = ruby.qnil().as_value();
    let no = ruby.qfalse().as_value();
    let unit = [zero, zero, no, nil];
    let fields = match event {
        WindowEvent::Resized(size) => [
            ruby.into_value(size.width),
            ruby.into_value(size.height),
            no,
            nil,
        ],
        WindowEvent::Moved(position) => [
            ruby.into_value(position.x),
            ruby.into_value(position.y),
            no,
            nil,
        ],
        WindowEvent::Focused(focused) => [zero, zero, ruby.into_value(*focused), nil],
        WindowEvent::CursorEntered { device_id } | WindowEvent::CursorLeft { device_id } => {
            [zero, zero, no, ruby.into_value(NativeDeviceId(*device_id))]
        }
        WindowEvent::CloseRequested
        | WindowEvent::Destroyed
        | WindowEvent::Started
        | WindowEvent::Suspended
        | WindowEvent::Resumed
        | WindowEvent::Stopped
        | WindowEvent::HoveredFileCancelled
        | WindowEvent::DecorationsClick => unit,
        _ => {
            return Err(not_bound(
                ruby,
                &format!("WindowEvent::{}", variant_name(&debug)),
            ))
        }
    };
    let array = ruby.ary_new_capa(fields.len() + 2);
    // Pushing onto a new Array of our own cannot fail: it is not frozen.
    let _ = array.push(ruby.to_symbol(variant_name(&debug)));
    for field in fields {
        let _ = array.push(field);
    }
    let _ = array.push(ruby.str_new(&debug));
    Ok(array.as_value())
}

/// A window's part of an `Event`: the window id, its `WindowEvent` or
/// `nil`, and tao's `Debug` text of the whole event.
fn window(
    ruby: &Ruby,
    whole: &Event<'_, UserEvent>,
    window_id: WindowId,
    event: Option<&WindowEvent<'_>>,
) -> Result<Value, Error> {
    let array = ruby.ary_new_capa(3);
    // Pushing onto a new Array of our own cannot fail: it is not frozen.
    let _ = array.push(ruby.into_value(NativeWindowId(window_id)));
    let _ = array.push(match event {
        Some(event) => window_event(ruby, event)?,
        None => ruby.qnil().as_value(),
    });
    let _ = array.push(ruby.str_new(&format!("{whole:?}")));
    Ok(array.as_value())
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
            &[start_cause(ruby, *cause, now), no, nil, nil],
        ),
        Event::UserEvent(()) => tagged(ruby, "UserEvent", &[nil, no, nil, nil]),
        Event::MainEventsCleared => tagged(ruby, "MainEventsCleared", &[nil, no, nil, nil]),
        Event::RedrawEventsCleared => tagged(ruby, "RedrawEventsCleared", &[nil, no, nil, nil]),
        Event::LoopDestroyed => tagged(ruby, "LoopDestroyed", &[nil, no, nil, nil]),
        Event::Reopen {
            has_visible_windows,
            ..
        } => tagged(
            ruby,
            "Reopen",
            &[nil, ruby.into_value(*has_visible_windows), nil, nil],
        ),
        Event::DeviceEvent {
            device_id,
            event: device_event,
            ..
        } => tagged(
            ruby,
            "DeviceEvent",
            &[nil, no, device(ruby, event, *device_id, device_event)?, nil],
        ),
        Event::WindowEvent {
            window_id,
            event: window_event,
            ..
        } => tagged(
            ruby,
            "WindowEvent",
            &[
                nil,
                no,
                nil,
                window(ruby, event, *window_id, Some(window_event))?,
            ],
        ),
        Event::RedrawRequested(window_id) => tagged(
            ruby,
            "RedrawRequested",
            &[nil, no, nil, window(ruby, event, *window_id, None)?],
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

    /// The `Debug` texts that `lib/ferro/tao/window_event.rb` and
    /// `event.rb` build in Ruby for the variants a caller can make.
    #[test]
    fn the_window_event_texts_the_ruby_side_copies_are_taos() {
        use tao::dpi::{PhysicalPosition, PhysicalSize};
        use tao::event::{DeviceId, Event, WindowEvent};
        use tao::window::WindowId;
        assert_eq!(
            format!("{:?}", WindowEvent::Resized(PhysicalSize::new(800, 600))),
            "Resized(PhysicalSize { width: 800, height: 600 })"
        );
        assert_eq!(
            format!("{:?}", WindowEvent::Moved(PhysicalPosition::new(-8, 30))),
            "Moved(PhysicalPosition { x: -8, y: 30 })"
        );
        assert_eq!(format!("{:?}", WindowEvent::Focused(true)), "Focused(true)");
        assert_eq!(format!("{:?}", WindowEvent::Destroyed), "Destroyed");
        // SAFETY: as `device_id_dummy` in device.rs: the dummy is only
        // formatted, never passed to tao.
        #[allow(unsafe_code)]
        let device_id = unsafe { DeviceId::dummy() };
        assert_eq!(
            format!("{:?}", WindowEvent::CursorEntered { device_id }),
            format!("CursorEntered {{ device_id: {device_id:?} }}")
        );
        assert_eq!(
            format!("{:?}", WindowEvent::CursorLeft { device_id }),
            format!("CursorLeft {{ device_id: {device_id:?} }}")
        );
        // SAFETY: as `window_id_dummy` in window.rs: the dummy is only
        // formatted, never passed to tao.
        #[allow(unsafe_code)]
        let window_id = unsafe { WindowId::dummy() };
        assert_eq!(
            format!("{:?}", Event::<()>::RedrawRequested(window_id)),
            format!("RedrawRequested({window_id:?})")
        );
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
