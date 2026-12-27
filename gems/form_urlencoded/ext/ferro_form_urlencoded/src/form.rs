// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! `form_urlencoded` 1.2.3's `Serializer` over a String target. Its
//! iterators, `parse` and `byte_serialize`, are in `iter.rs`.
//!
//! A `Serializer` operation crosses as `[name, args...]`, and runs on a
//! fresh `form_urlencoded` `Serializer` each time, as the Ruby `Serializer`
//! holds its target, its start position, and its encoding override itself.
//! Each operation but `clear` only pushes onto the target, so Ruby asks for
//! the text it pushes (`form_serialize_tail`) and appends it in place.

use ferro_form_urlencoded_core::form::{refusal, suffix_start, tail, Operation};
use ferro_form_urlencoded_dylib::form_urlencoded::Serializer;
use ferro_form_urlencoded_dylib::{encodings_from_ruby, operation_from_ruby};
use ferro_magnus_dylib::magnus;
use magnus::{function, prelude::*, Error, RArray, RModule, RString, Ruby};

use crate::guarded;

/// The `RuntimeError` for encodings `form_urlencoded` did not ask for.
fn mismatch(ruby: &Ruby, message: String) -> Error {
    Error::new(ruby.exception_runtime_error(), message)
}

/// The start a `Serializer::for_suffix(target, start_position)` keeps, which
/// the Ruby `Serializer` stores.
fn form_suffix_start(target: RString, start_position: usize) -> usize {
    suffix_start(target.len(), start_position)
}

/// One `Serializer::for_suffix(&mut target, start_position)` operation
/// (`src/lib.rs:208-345`): the target's text afterwards.
fn form_serialize(
    ruby: &Ruby,
    target: String,
    start_position: usize,
    operation: RArray,
    encodings: Option<RArray>,
) -> Result<String, Error> {
    let operation = operation_from_ruby(ruby, operation)?;
    if let Some(message) = refusal(&target, start_position, &operation) {
        return Err(Error::new(ruby.exception_arg_error(), message));
    }
    let encodings = encodings_from_ruby(encodings)?;
    guarded(ruby, move || {
        let mut target = target;
        {
            let encode = encodings.encoder();
            let mut serializer = Serializer::for_suffix(&mut target, start_position);
            if encodings.is_some() {
                serializer.encoding_override(Some(&encode));
            }
            operation.apply(&mut serializer);
        }
        encodings
            .finish()
            .map_err(|message| mismatch(ruby, message))?;
        Ok(target)
    })
}

/// The text one `Serializer` operation but `clear` appends
/// (`src/lib.rs:247-325`), for a target whose suffix from the start position
/// is empty or not, so that Ruby appends it to the target in place. Every
/// such operation only pushes, and pushes a `&` first only when the target is
/// longer than the start position (`src/lib.rs:366-370`), so a target of one
/// byte or none, with the start at 0, gets the same `&` as the real one.
fn form_serialize_tail(
    ruby: &Ruby,
    has_suffix: bool,
    operation: RArray,
    encodings: Option<RArray>,
) -> Result<String, Error> {
    let operation = operation_from_ruby(ruby, operation)?;
    if matches!(operation, Operation::Clear) {
        return Err(Error::new(
            ruby.exception_arg_error(),
            "clear appends nothing",
        ));
    }
    let encodings = encodings_from_ruby(encodings)?;
    guarded(ruby, move || {
        tail(has_suffix, &operation, &encodings).map_err(|message| mismatch(ruby, message))
    })
}

pub fn define(native: RModule) -> Result<(), Error> {
    native.define_singleton_method("form_suffix_start", function!(form_suffix_start, 2))?;
    native.define_singleton_method("form_serialize", function!(form_serialize, 4))?;
    native.define_singleton_method("form_serialize_tail", function!(form_serialize_tail, 3))?;
    Ok(())
}
