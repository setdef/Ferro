// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! `form_urlencoded` as a Rust shared library, the one copy that every Ferro
//! gem's extension in a process uses, with the Ruby objects that stand for its
//! iterators (`gems/form_urlencoded/docs/contributors/design.md`).
//!
//! rustc links `form_urlencoded` into this library and exports its public
//! symbols. A crate that depends on this one, and on `form_urlencoded`,
//! finds `form_urlencoded` already in a shared library, so rustc links its
//! code against this library rather than copying `form_urlencoded` into
//! the crate.
//!
//! magnus takes a Ruby object as a wrapped type only where the object's type
//! record is the one that type's `TypedData` answers (magnus 0.10.0
//! `src/r_typed_data.rs:363-403`). The record is a static of the crate that
//! wraps the type, so the types are here, in the one copy of the library in a
//! process: every Ferro gem's extension that takes or makes a `Parse` then
//! shares one record, and each takes the values the others made
//! (`gems/form_urlencoded/docs/contributors/design.md`, "Wrapped types").

pub use form_urlencoded;

use std::collections::VecDeque;
use std::sync::{Mutex, MutexGuard, PoisonError};

use ferro_form_urlencoded_core::form::{Encodings, Operation};
use ferro_form_urlencoded_core::iter::{empty_parse, Owned};
use ferro_magnus_dylib::magnus;
use form_urlencoded::{ByteSerialize, Parse};
use magnus::{prelude::*, Error, RArray, RString, Ruby, Symbol};

// rustc links a crate only where code refers to it. This takes
// percent-encoding, which form_urlencoded uses, from its library.
use ferro_percent_encoding_dylib as _;

/// The Ruby `Ferro::FormUrlencoded::Native::Parse`, which
/// `Ferro::FormUrlencoded::Parse` holds.
#[magnus::wrap(class = "Ferro::FormUrlencoded::Native::Parse", free_immediately, size)]
pub struct NativeParse(Mutex<Owned<Parse<'static>>>);

impl NativeParse {
    /// `parse`, to wrap as a Ruby object.
    #[must_use]
    pub const fn new(parse: Owned<Parse<'static>>) -> Self {
        Self(Mutex::new(parse))
    }

    /// The iterator, locked. A panic while it was locked leaves it as it was.
    pub fn lock(&self) -> MutexGuard<'_, Owned<Parse<'static>>> {
        self.0.lock().unwrap_or_else(PoisonError::into_inner)
    }
}

/// A `Parse` over nothing, which Ruby 4.1 allocates before it loads the
/// copy it makes of another Ractor's `Parse` into it: a copy of the one
/// `ferro_form_urlencoded_core::iter::prepare` made as the extension was
/// initialized, with no call into `form_urlencoded`.
impl Default for NativeParse {
    fn default() -> Self {
        Self::new(empty_parse())
    }
}

/// The Ruby `Ferro::FormUrlencoded::Native::ByteSerialize`, which
/// `Ferro::FormUrlencoded::ByteSerialize` holds.
#[magnus::wrap(
    class = "Ferro::FormUrlencoded::Native::ByteSerialize",
    free_immediately,
    size
)]
pub struct NativeByteSerialize(Mutex<Owned<ByteSerialize<'static>>>);

impl NativeByteSerialize {
    /// `chunks`, to wrap as a Ruby object.
    #[must_use]
    pub const fn new(chunks: Owned<ByteSerialize<'static>>) -> Self {
        Self(Mutex::new(chunks))
    }

    /// The iterator, locked. A panic while it was locked leaves it as it was.
    pub fn lock(&self) -> MutexGuard<'_, Owned<ByteSerialize<'static>>> {
        self.0.lock().unwrap_or_else(PoisonError::into_inner)
    }
}

/// The `Serializer` operation a Ruby `[name, args...]` names, as a
/// `Ferro::FormUrlencoded::Serializer` hands it to its native layer, or to a
/// target that writes the pairs itself.
///
/// # Errors
///
/// `ArgumentError` for a name no `Serializer` method has, and the error
/// magnus raises for arguments of other classes.
pub fn operation_from_ruby(ruby: &Ruby, operation: RArray) -> Result<Operation, Error> {
    let name: Symbol = operation.entry(0)?;
    Ok(match name.name()?.as_ref() {
        "none" => Operation::None,
        "clear" => Operation::Clear,
        "append_pair" => Operation::AppendPair(operation.entry(1)?, operation.entry(2)?),
        "append_key_only" => Operation::AppendKeyOnly(operation.entry(1)?),
        "extend_pairs" => Operation::ExtendPairs(operation.entry(1)?),
        "extend_keys_only" => Operation::ExtendKeysOnly(operation.entry(1)?),
        other => {
            return Err(Error::new(
                ruby.exception_arg_error(),
                format!("no Serializer method {other}"),
            ))
        }
    })
}

/// The encodings, as `[[input, bytes], ...]`, or `None` for no encoding
/// override. Each entry is copied out of Ruby at once.
///
/// # Errors
///
/// The error magnus raises for entries of other classes.
pub fn encodings_from_ruby(encodings: Option<RArray>) -> Result<Encodings, Error> {
    let Some(entries) = encodings else {
        return Ok(Encodings::none());
    };
    let mut queue = VecDeque::new();
    for entry in entries {
        let entry = RArray::try_convert(entry)?;
        let input: String = entry.entry(0)?;
        let bytes: RString = entry.entry(1)?;
        queue.push_back((input, bytes.to_bytes().to_vec()));
    }
    Ok(Encodings::replaying(queue))
}
