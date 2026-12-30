// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0 OR Zlib

//! The conversions, both ways, between raw-window-handle's handles and the
//! Ruby objects that stand for them, which this gem's extension and every
//! other gem's use (`gems/raw_window_handle/docs/contributors/design.md`,
//! "Numbers, and the lookup").

use std::fmt::Display;

use ferro_magnus_dylib::magnus::{
    kwargs, value::ReprValue, ArgList, Error, Exception, Integer, IntoValue, Module, RArray,
    RClass, RModule, Ruby, TryConvert, Value,
};
use ferro_raw_window_handle_core::{
    self as core, panic_of, DisplayNumbers, HeldDisplay, HeldWindow, Source, WindowNumbers, Written,
};
use raw_window_handle::{HasDisplayHandle, HasWindowHandle};

use crate::error::{caught, panicked, raised, refused, zero};
use crate::gvl::without_gvl;

/// A type whose Ruby counterpart is a plain Ruby object.
pub trait RubyValue: Sized {
    /// What `value` stands for.
    ///
    /// # Errors
    ///
    /// `TypeError` for an object that stands for no value of the type, or
    /// whose field is neither an Integer nor a `nil` the crate's field takes,
    /// and `RangeError` for a number that the field can't hold.
    fn from_ruby(value: Value) -> Result<Self, Error>;

    /// The Ruby object that stands for `self`.
    ///
    /// # Errors
    ///
    /// An exception raised as Ruby makes the object, such as one that an
    /// interrupt raises.
    fn into_ruby(self, ruby: &Ruby) -> Result<Value, Error>;
}

/// `Ferro::RawWindowHandle`, which `ferro/raw_window_handle` defines before
/// any extension that uses this library loads.
pub fn gem(ruby: &Ruby) -> Result<RModule, Error> {
    ruby.class_object()
        .const_get::<_, RModule>("Ferro")?
        .const_get("RawWindowHandle")
}

/// Whether `value.display` would call `Kernel#display`, which prints the
/// object and answers `nil`, or a copy of it, as Delegator has: a method
/// written in C that takes a port, where a field's reader takes nothing.
fn has_only_kernels_display(value: Value) -> Result<bool, Error> {
    let display = Ruby::get_with(value).to_symbol("display");
    let class = value.class();
    if !class.funcall::<_, _, bool>("method_defined?", (display,))? {
        return Ok(false);
    }
    let method: Value = class.funcall("instance_method", (display,))?;
    let arity: i64 = method.funcall("arity", ())?;
    let source: Value = method.funcall("source_location", ())?;
    Ok(arity == -1 && source.is_nil())
}

/// The `NoMethodError` for `value`, which lacks the method `name`, as Ruby
/// words it.
fn no_method(value: Value, name: &str) -> Result<Error, Error> {
    let ruby = Ruby::get_with(value);
    let message = format!(
        "undefined method '{name}' for an instance of {}",
        real_class(&ruby, value)
    );
    ruby.exception_no_method_error()
        .funcall::<_, _, Exception>(
            "new",
            (
                message,
                ruby.to_symbol(name),
                ruby.ary_new(),
                kwargs!(&ruby, "receiver" => value),
            ),
        )
        .map(Error::from)
}

/// What `Kernel`'s method `name` answers when bound and called with `call`,
/// the object and then the arguments, whatever methods of its own the object
/// has, or lacks as a `BasicObject` does.
fn bound_from_kernel<T: TryConvert>(
    ruby: &Ruby,
    name: &str,
    call: impl ArgList,
) -> Result<T, Error> {
    let method: Value = ruby
        .module_kernel()
        .funcall("instance_method", (ruby.to_symbol(name),))?;
    method.funcall("bind_call", call)
}

/// The class Ruby's messages name for `value`: the one `Kernel#class`
/// answers, which no singleton method hides.
fn real_class(ruby: &Ruby, value: Value) -> String {
    bound_from_kernel::<Value>(ruby, "class", (value,))
        .map_or_else(|_| value.class().to_string(), |class| class.to_string())
}

/// `TypeError` for `value`, worded as Ruby words a wrong argument's.
pub fn wrong_type(ruby: &Ruby, value: Value, expected: impl Display) -> Error {
    Error::new(
        ruby.exception_type_error(),
        format!(
            "wrong argument type {} (expected {expected})",
            real_class(ruby, value)
        ),
    )
}

/// A Ruby object whose methods have the names of raw-window-handle's fields.
struct Fields(Value);

/// `value` where it is an Integer. Ruby's conversions to Rust's integers take
/// any object with `to_int`, which would truncate a Float into another
/// window's number.
fn only_integer(value: Value) -> Result<Value, Error> {
    Integer::from_value(value)
        .map(ReprValue::as_value)
        .ok_or_else(|| wrong_type(&Ruby::get_with(value), value, "Integer"))
}

impl Source for Fields {
    type Value = Value;
    type Error = Error;

    fn value(&self, name: &str) -> Result<Value, Error> {
        // Of the fields' names, Kernel has a method for `display` alone.
        if name == "display" && has_only_kernels_display(self.0)? {
            return Err(no_method(self.0, name)?);
        }
        self.0.funcall_public(name, ())
    }

    fn is_none(&self, value: Value) -> bool {
        value.is_nil()
    }

    fn i32(&self, value: Value) -> Result<i32, Error> {
        i32::try_convert(only_integer(value)?)
    }

    fn u32(&self, value: Value) -> Result<u32, Error> {
        u32::try_convert(only_integer(value)?)
    }

    fn u64(&self, value: Value) -> Result<u64, Error> {
        u64::try_convert(only_integer(value)?)
    }

    fn isize(&self, value: Value) -> Result<isize, Error> {
        isize::try_convert(only_integer(value)?)
    }

    fn usize(&self, value: Value) -> Result<usize, Error> {
        usize::try_convert(only_integer(value)?)
    }

    fn zero(&self) -> Error {
        zero(&Ruby::get_with(self.0))
    }
}

/// The struct a Ruby handle stands for: `value` itself, or the one inside a
/// `WindowHandle`, a `DisplayHandle`, a `RawWindowHandle`, or a
/// `RawDisplayHandle`, whose classes are `borrowed` and `raw`.
fn inner(ruby: &Ruby, value: Value, borrowed: &str, raw: &str) -> Result<Value, Error> {
    let gem = gem(ruby)?;
    let mut value = value;
    if value.is_kind_of(gem.const_get::<_, RClass>(borrowed)?) {
        value = value.funcall("as_raw", ())?;
    }
    if value.is_kind_of(gem.const_get::<_, RClass>(raw)?) {
        value = value.funcall::<_, _, RArray>("deconstruct", ())?.entry(0)?;
    }
    Ok(value)
}

/// What `read` makes of `value` by the name of its class, or of its nearest
/// ancestor for whose name it makes anything, without the namespace. So a
/// project's own class, named for raw-window-handle's struct and with its
/// fields, stands for the struct too.
fn by_class_name<T>(
    value: Value,
    mut read: impl FnMut(&str) -> Result<Option<T>, Error>,
) -> Result<Option<T>, Error> {
    for ancestor in value.class().ancestors() {
        let Some(name) = ancestor.funcall::<_, _, Option<String>>("name", ())? else {
            continue;
        };
        if let Some(found) = read(name.rsplit("::").next().unwrap_or(&name))? {
            return Ok(Some(found));
        }
    }
    Ok(None)
}

/// The Integer or `nil` for `number`.
fn integer(ruby: &Ruby, number: Written) -> Value {
    match number {
        Written::Nothing => ruby.qnil().as_value(),
        Written::I32(number) => number.into_value_with(ruby),
        Written::U32(number) => number.into_value_with(ruby),
        Written::U64(number) => number.into_value_with(ruby),
        Written::Isize(number) => number.into_value_with(ruby),
        Written::Usize(number) => number.into_value_with(ruby),
    }
}

/// The object of the gem's class `name` with `numbers` as its fields.
fn handle(ruby: &Ruby, name: &str, numbers: &[Written]) -> Result<Value, Error> {
    let class: RClass = gem(ruby)?.const_get(name)?;
    // raw-window-handle 0.6.2 has no struct with more than two fields.
    // `Data.new` turns positional arguments into the keywords that its
    // `initialize` takes, so `new` is called, not `new_instance`.
    match *numbers {
        [] => class.funcall("new", ()),
        [only] => class.funcall("new", (integer(ruby, only),)),
        [first, second, ..] => class.funcall("new", (integer(ruby, first), integer(ruby, second))),
    }
}

/// `inner` as the gem's class `raw`'s variant, in the gem's class
/// `borrowed`.
fn wrapped(ruby: &Ruby, inner: Value, borrowed: &str, raw: &str) -> Result<Value, Error> {
    let gem = gem(ruby)?;
    let raw: Value = gem.const_get::<_, RClass>(raw)?.funcall("from", (inner,))?;
    gem.const_get::<_, RClass>(borrowed)?
        .funcall("borrow_raw", (raw,))
}

/// A window's handle: from a `WindowHandle`, a `RawWindowHandle`, or an
/// object of a class named for one of raw-window-handle's structs, and into a
/// `WindowHandle`.
impl RubyValue for WindowNumbers {
    fn from_ruby(value: Value) -> Result<Self, Error> {
        let ruby = Ruby::get_with(value);
        let handle = inner(&ruby, value, "WindowHandle", "RawWindowHandle")?;
        by_class_name(handle, |name| Self::read(name, &Fields(handle)))?
            .ok_or_else(|| wrong_type(&ruby, value, "a window handle"))
    }

    fn into_ruby(self, ruby: &Ruby) -> Result<Value, Error> {
        let handle = handle(ruby, self.struct_name(), &self.write())?;
        wrapped(ruby, handle, "WindowHandle", "RawWindowHandle")
    }
}

/// A display's handle, as a window's.
impl RubyValue for DisplayNumbers {
    fn from_ruby(value: Value) -> Result<Self, Error> {
        let ruby = Ruby::get_with(value);
        let handle = inner(&ruby, value, "DisplayHandle", "RawDisplayHandle")?;
        by_class_name(handle, |name| Self::read(name, &Fields(handle)))?
            .ok_or_else(|| wrong_type(&ruby, value, "a display handle"))
    }

    fn into_ruby(self, ruby: &Ruby) -> Result<Value, Error> {
        let handle = handle(ruby, self.struct_name(), &self.write())?;
        wrapped(ruby, handle, "DisplayHandle", "RawDisplayHandle")
    }
}

/// The Ruby `WindowHandle` for the handle `window` lends, which every Ferro
/// gem whose crate takes a window accepts. An `AppKit` window's holds the
/// window's number, so call this on the main thread for one.
///
/// # Errors
///
/// The gem's `HandleError` where `window` answers one, `ThreadError` for an
/// `AppKit` window off the main thread, `ArgumentError` for a view that is no
/// window's content view, and `RuntimeError` for a panic.
pub fn window_into_ruby(ruby: &Ruby, window: &impl HasWindowHandle) -> Result<Value, Error> {
    caught(ruby, || window.window_handle().map(WindowNumbers::of))?
        .map_err(|error| raised(ruby, error))?
        .map_err(|refusal| refused(ruby, refusal))?
        .into_ruby(ruby)
}

/// The Ruby `DisplayHandle` for the handle `display` lends.
///
/// # Errors
///
/// The gem's `HandleError` where `display` answers one, and `RuntimeError` for
/// a panic.
pub fn display_into_ruby(ruby: &Ruby, display: &impl HasDisplayHandle) -> Result<Value, Error> {
    caught(ruby, || display.display_handle().map(DisplayNumbers::of))?
        .map_err(|error| raised(ruby, error))?
        .map_err(|refusal| refused(ruby, refusal))?
        .into_ruby(ruby)
}

/// Runs `job` with the window and the display that two Ruby handles stand
/// for, or `None` for a `nil`, and answers its value.
///
/// `job` runs with the GVL released, so it must not touch a Ruby object, and
/// on the main thread for an `AppKit` window, which stays open to it until it
/// returns.
///
/// # Errors
///
/// What `RubyValue::from_ruby` raises; `ArgumentError` for an `AppKit` number
/// that no window has, and for a handle with an address in it; `ThreadError`
/// where nothing reaches the main thread; `RuntimeError` for a panic in
/// `job`; and the exception an interrupt raised.
pub fn with_held<T: Send>(
    ruby: &Ruby,
    window: Value,
    display: Value,
    job: impl FnOnce(Option<&HeldWindow>, Option<&HeldDisplay>) -> T + Send,
) -> Result<T, Error> {
    let window = optional(window, WindowNumbers::from_ruby)?;
    let display = optional(display, DisplayNumbers::from_ruby)?;
    without_gvl(ruby, || core::with_held(window, display, job))?
        .unwrap_or_else(|payload| Err(panic_of(payload.as_ref())))
        .map_err(|panic| panicked(ruby, &panic))?
        .map_err(|refusal| refused(ruby, refusal))
}

/// What `convert` makes of `value`, or `None` for `nil`.
fn optional<T>(
    value: Value,
    convert: impl FnOnce(Value) -> Result<T, Error>,
) -> Result<Option<T>, Error> {
    if value.is_nil() {
        Ok(None)
    } else {
        convert(value).map(Some)
    }
}
