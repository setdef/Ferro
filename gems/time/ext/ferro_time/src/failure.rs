// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! What a call into time can fail with, in Rust values, and the Ruby
//! exception each becomes (`gems/time/docs/contributors/design.md`, "Errors").
//!
//! time's error types are enums of enums. Each leaf is a Ruby class nested
//! under the variant it sits in, so a parse that fails on its year raises
//! `Ferro::Time::Error::Parse::ParseFromDescription::InvalidComponent`
//! with `"year"`. The Ruby class builds time's `Display` text from the
//! fields it is given; `failure::tests` pins each text against time.

use magnus::{prelude::*, Error, Exception, ExceptionClass, IntoValue, Ruby, Value};

use crate::namespace;
pub use ferro_time_core::failure::*;

/// A failure as Ruby raises it.
pub trait Raise {
    /// The Ruby exception, which may look up classes and allocate.
    fn into_error(self, ruby: &Ruby) -> Error;

    /// The Ruby exception as an object, not yet raised.
    fn into_exception(self, ruby: &Ruby) -> Result<Exception, Error>;
}

impl Raise for Failure {
    fn into_error(self, ruby: &Ruby) -> Error {
        match self.target() {
            Target::Range(message) => Error::new(ruby.exception_range_error(), message),
            Target::Type(message) => Error::new(ruby.exception_type_error(), message),
            Target::Argument(message) => Error::new(ruby.exception_arg_error(), message),
            Target::Io(message) => Error::new(ruby.exception_io_error(), message),
            Target::Time(path, args) => {
                instance(ruby, path, &args).map_or_else(|error| error, Error::from)
            }
        }
    }

    fn into_exception(self, ruby: &Ruby) -> Result<Exception, Error> {
        let (class, message) = match self.target() {
            Target::Time(path, args) => return instance(ruby, path, &args),
            Target::Range(message) => (ruby.exception_range_error(), message),
            Target::Type(message) => (ruby.exception_type_error(), message),
            Target::Argument(message) => (ruby.exception_arg_error(), message),
            Target::Io(message) => (ruby.exception_io_error(), message),
        };
        class.new_instance((message,))
    }
}

/// `Ferro::Time::<path>.new(*args)`.
fn instance(ruby: &Ruby, path: &str, args: &[Arg]) -> Result<Exception, Error> {
    let found = path
        .split("::")
        .try_fold(namespace(ruby)?.as_value(), |module, name| {
            module.funcall::<_, _, Value>("const_get", (name, false))
        })?;
    let class = ExceptionClass::try_convert(found)?;
    // `new` allocates the exception before it reads its arguments, and
    // Ruby's collector scans the machine stack conservatively but not
    // Rust's heap (magnus 0.10.0 `src/into_value.rs:128-132`), so the
    // arguments stay in an array on the stack. A `Vec<Value>` let a
    // collection free them. Registering each with the collector instead
    // (`BoxValue`) edits a VM-wide list without a lock on Ruby 4.0.9
    // (`gc.c:3444-3488`) and crashes under parallel Ractors.
    assert!(
        args.len() <= MOST_ARGS,
        "an error takes at most {MOST_ARGS} arguments"
    );
    let mut values = [ruby.qnil().as_value(); MOST_ARGS];
    for (slot, arg) in values.iter_mut().zip(args) {
        *slot = match arg {
            Arg::Str(value) => value.as_str().into_value_with(ruby),
            Arg::Bool(value) => value.into_value_with(ruby),
            Arg::Index(value) => value.into_value_with(ruby),
        };
    }
    class.funcall("new", &values[..args.len()])
}
