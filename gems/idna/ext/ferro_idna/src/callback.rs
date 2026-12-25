// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The Ruby code idna calls in the middle of its work: the
//! `output_as_unicode` callback `to_user_interface` and `process` take, and
//! the sinks `process` writes to (`gems/idna/docs/contributors/design.md`,
//! "Sinks").
//!
//! idna calls each inside its processing, on the calling thread with the
//! GVL held, so Ruby code may run there. magnus calls Ruby under
//! `rb_protect`, so an exception comes back as an `Err` rather than
//! unwinding through idna's frames. The first one is kept in a `Failure`
//! that the callback and the sinks share. After it, no Ruby code runs: the
//! callback answers `false` and each sink fails every write, so idna stops
//! at its next write, and the caller raises the exception once idna
//! returns.

use std::cell::RefCell;
use std::fmt;

use ferro_magnus_dylib::magnus::{prelude::*, Error, RArray, Ruby, Value};

/// The first exception the callback or a sink raised during one call into
/// idna. It lives in that call's frame, on the stack, where Ruby's garbage
/// collector finds the exception it holds.
#[derive(Default)]
pub struct Failure(RefCell<Option<Error>>);

impl Failure {
    fn failed(&self) -> bool {
        self.0.borrow().is_some()
    }

    fn keep(&self, error: Error) {
        self.0.borrow_mut().get_or_insert(error);
    }

    /// The exception, if any, for the caller to raise.
    pub fn take(&self) -> Option<Error> {
        self.0.borrow_mut().take()
    }
}

/// A Ruby callable standing in for idna's `FnMut(&[char], &[char], bool)
/// -> bool`.
pub struct OutputAsUnicode<'r> {
    ruby: &'r Ruby,
    callable: Value,
    failure: &'r Failure,
}

impl<'r> OutputAsUnicode<'r> {
    pub const fn new(ruby: &'r Ruby, callable: Value, failure: &'r Failure) -> Self {
        Self {
            ruby,
            callable,
            failure,
        }
    }

    /// Calls the callable with the label, the TLD, and the bidi flag, and
    /// answers whether its result is truthy. After a failure it answers
    /// `false`, Punycode, without calling it.
    pub fn decide(&self, label: &[char], tld: &[char], is_bidi: bool) -> bool {
        if self.failure.failed() {
            return false;
        }
        match self
            .callable
            .funcall::<_, _, Value>("call", (self.chars(label), self.chars(tld), is_bidi))
        {
            Ok(answer) => answer.to_bool(),
            Err(error) => {
                self.failure.keep(error);
                false
            }
        }
    }

    /// `chars` as Ruby holds a `&[char]`: an Array of one-character
    /// Strings, as `Punycode.decode` answers one
    /// (`docs/contributors/design/translation.md`, the `char` row).
    fn chars(&self, chars: &[char]) -> RArray {
        self.ruby
            .ary_from_vec(chars.iter().map(char::to_string).collect::<Vec<_>>())
    }
}

/// A Ruby callable standing in for idna's `W: fmt::Write`: Ruby makes one
/// for each sink, which appends a piece to a String or gives it to an
/// object's `write`, and raises what Ruby raises for a sink that refuses
/// it.
pub struct Sink<'r> {
    ruby: &'r Ruby,
    write: Value,
    failure: &'r Failure,
}

impl<'r> Sink<'r> {
    pub const fn new(ruby: &'r Ruby, write: Value, failure: &'r Failure) -> Self {
        Self {
            ruby,
            write,
            failure,
        }
    }
}

/// Fails the write that idna is making, which idna reports as `SinkError`
/// or, inside a Punycode label, as a panic
/// (`ferro_idna_core::uts46::FAILED_PUNYCODE_WRITE`), which the hook keeps quiet.
fn failed_write() -> fmt::Result {
    ferro_idna_core::hush();
    Err(fmt::Error)
}

impl fmt::Write for Sink<'_> {
    /// Gives the callable `piece`, as a UTF-8 String, even an empty one,
    /// since a Rust writer sees each `write_str` too. After a failure it
    /// fails without calling it.
    fn write_str(&mut self, piece: &str) -> fmt::Result {
        if self.failure.failed() {
            return failed_write();
        }
        match self
            .write
            .funcall::<_, _, Value>("call", (self.ruby.str_new(piece),))
        {
            Ok(_) => Ok(()),
            Err(error) => {
                self.failure.keep(error);
                failed_write()
            }
        }
    }
}
