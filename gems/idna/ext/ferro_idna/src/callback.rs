// SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The `output_as_unicode` callback idna's `to_user_interface` and
//! `process` take, run as a Ruby callable
//! (`gems/idna/docs/contributors/design.md`, "Callbacks and sinks").
//!
//! idna calls it inside its processing, on the calling thread with the GVL
//! held, so Ruby code may run there. magnus calls Ruby under `rb_protect`,
//! so an exception comes back as an `Err` rather than unwinding through
//! idna's frames. The first one is kept, every later call answers `false`
//! without running Ruby, and the caller raises it once idna returns.

use magnus::{prelude::*, Error, RArray, Ruby, Value};

/// A Ruby callable standing in for idna's `FnMut(&[char], &[char], bool)
/// -> bool`, and the first exception it raised.
pub struct OutputAsUnicode<'r> {
    ruby: &'r Ruby,
    callable: Value,
    failure: Option<Error>,
}

impl<'r> OutputAsUnicode<'r> {
    pub const fn new(ruby: &'r Ruby, callable: Value) -> Self {
        Self {
            ruby,
            callable,
            failure: None,
        }
    }

    /// Calls the callable with the label, the TLD, and the bidi flag, and
    /// answers whether its result is truthy. After a failure it answers
    /// `false`, Punycode, without calling it again.
    pub fn decide(&mut self, label: &[char], tld: &[char], is_bidi: bool) -> bool {
        if self.failure.is_some() {
            return false;
        }
        match self
            .callable
            .funcall::<_, _, Value>("call", (self.chars(label), self.chars(tld), is_bidi))
        {
            Ok(answer) => answer.to_bool(),
            Err(error) => {
                self.failure = Some(error);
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

    /// The exception the callable raised, if any.
    pub fn finish(self) -> Result<(), Error> {
        self.failure.map_or(Ok(()), Err)
    }
}
