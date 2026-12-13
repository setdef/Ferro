// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! Copies between Ruby's memory and Rust's that raise `NoMemoryError` when
//! memory runs out, as Ruby's own copies do, rather than end the process
//! (`gems/time/docs/contributors/design.md`, "Running out of memory").
//!
//! The functions from `protected` to `display_str` are ferro-rfd's
//! (`gems/rfd/ext/ferro_rfd/src/memory.rs`) as it has them, less the ones
//! this gem doesn't call; the functions after them are this gem's own.
//!
//! Rust's standard library aborts the process when an allocation fails
//! (`handle_alloc_error`, Rust 1.100.1 `library/std/src/alloc.rs:445-452`),
//! which `catch_unwind` cannot catch. So the extension copies a Ruby String
//! into Rust only where Rust must own the bytes, through
//! `try_reserve_exact`; everywhere else Ruby makes the String, from bytes
//! the extension borrows, and raises `NoMemoryError` itself
//! (`ruby_xmalloc`, Ruby v4.0.10 `gc.c:5144-5148`).
//!
//! magnus 0.9.4 makes Strings and Arrays without `rb_protect`
//! (`src/r_string.rs:62-67`, `:233-237`; `src/r_array.rs:75-77`), so
//! `NoMemoryError` would jump out of them with `longjmp`, over Rust frames
//! that own values, which the Rust Reference makes undefined
//! (setdef/Ferro#488). Every call here that makes a Ruby object runs inside
//! magnus's `protect`, in a closure that owns nothing with a destructor, so
//! the jump lands in `protect` and skips nothing that needs dropping.
//!
//! Once Ruby has raised `NoMemoryError`, nothing here asks it for memory
//! until magnus raises that error: Ruby ends the process, printing
//! "[FATAL] failed to allocate memory", when memory runs out again while it
//! still marks the first failure (`rb_memerror`, `gc.c:5096-5121`), and
//! clears the mark only as the error is raised (`rb_longjmp`,
//! `eval.c:635-640`).

use std::{fmt, io};

use magnus::rb_sys::{protect, AsRawValue};
use magnus::value::ReprValue;
use magnus::{Error, RArray, RString, Ruby};

/// The most bytes an `Appender` holds before Ruby takes them: enough that a
/// long text costs few calls into Ruby, few enough to sit on the stack.
const CHUNK: usize = 8192;

/// Runs `allocate` inside magnus's `protect`, and answers what it made, or
/// the exception Ruby raised meanwhile.
fn protected<T: ReprValue>(allocate: impl FnOnce() -> T) -> Result<T, Error> {
    let mut made = None;
    protect(|| {
        let value = allocate();
        let raw = value.as_value().as_raw();
        made = Some(value);
        raw
    })?;
    let Some(made) = made else {
        unreachable!("rb_protect reported no exception, so the closure returned")
    };
    Ok(made)
}

/// Whether Ruby's String functions take `len` bytes, as `make` (one of
/// them) declares its length: a `long` before Ruby 4.1, which is 32 bits on
/// Windows, and `rb_len_t` from Ruby 4.1 on. magnus casts a longer length
/// with `as`, which would keep only its low bits.
fn fits<L: TryFrom<usize>>(
    _make: unsafe extern "C" fn(*const std::ffi::c_char, L) -> rb_sys::VALUE,
    len: usize,
) -> bool {
    L::try_from(len).is_ok()
}

/// The `ArgumentError` Ruby raises for a String longer than its lengths
/// hold, as `String#<<` words it (`translation.md`, "The error rule").
fn too_big(ruby: &Ruby) -> Error {
    Error::new(ruby.exception_arg_error(), "string sizes too big")
}

/// A new binary String with a copy of `bytes`, which Ruby allocates.
pub fn binary_str(ruby: &Ruby, bytes: &[u8]) -> Result<RString, Error> {
    if !fits(rb_sys::rb_str_new, bytes.len()) {
        return Err(too_big(ruby));
    }
    protected(|| ruby.str_from_slice(bytes))
}

/// A new UTF-8 String with a copy of `text`, which Ruby allocates.
pub fn utf8_str(ruby: &Ruby, text: &str) -> Result<RString, Error> {
    if !fits(rb_sys::rb_utf8_str_new, text.len()) {
        return Err(too_big(ruby));
    }
    protected(|| ruby.str_new(text))
}

/// A new binary String with the bytes of `source`, which Ruby copies from
/// `source`'s buffer. `rb_str_new` sizes its buffer in `size_t`
/// (`str_enc_new`, Ruby v4.0.10 `string.c:1071-1115`), so it copies a
/// String of any length, where Ruby's copies of a whole String through
/// `str_replace_shared_without_enc` overflow a 32-bit `long` for one of
/// `2**31 - 1` bytes (`string.c:1470-1481`) and crash.
pub fn binary_copy(ruby: &Ruby, source: RString) -> Result<RString, Error> {
    let raw = source.as_raw();
    // SAFETY: magnus asks that Ruby neither free nor change `source` while
    // the slice lives (`RString::as_slice`, magnus 0.9.4
    // `src/r_string.rs:714-742`). `rb_str_new` doesn't run Ruby code, so nothing
    // changes it. A GC that `rb_str_new` starts for memory neither frees nor
    // moves it: `raw` is on this frame's stack until the guard below, and
    // Ruby's collector marks and pins what the stack holds (Ruby v4.0.10
    // `gc/default/default.c:4526-4545`), compaction moves only what it may
    // (`:5647-5657`), and the reference update keeps a pinned String's
    // buffer where it is (`gc.c:4152-4167`). The GC runs finalizers only
    // later, from a postponed job (`gc_finalize_deferred_register`,
    // `default.c:2955-2959`).
    #[allow(unsafe_code)]
    let bytes = unsafe { source.as_slice() };
    let copy = binary_str(ruby, bytes);
    rb_sys::rb_gc_guard!(raw);
    copy
}

/// A buffer of `len` bytes' capacity for Rust to own. Where the allocator
/// refuses it, Ruby collects garbage once and the buffer is asked for
/// again, as Ruby's own allocator does (`TRY_WITH_GC`, Ruby v4.0.10
/// `gc/default/default.c:8240-8263`); a second refusal raises Ruby's
/// `NoMemoryError`. The collection runs finalizers (`rb_gc_impl_start`,
/// `:6841-6865`), so `len` is asked for again after it.
fn reserved(ruby: &Ruby, len: impl Fn() -> usize) -> Result<Vec<u8>, Error> {
    let mut buffer = Vec::new();
    if buffer.try_reserve_exact(len()).is_ok() {
        return Ok(buffer);
    }
    protected(|| {
        ruby.gc_start();
        ruby.qnil()
    })?;
    if buffer.try_reserve_exact(len()).is_ok() {
        return Ok(buffer);
    }
    Err(no_memory())
}

/// Ruby's `NoMemoryError`, "failed to allocate memory", which Ruby raises
/// when it cannot allocate memory.
fn no_memory() -> Error {
    let raised = protect(|| {
        // SAFETY: `rb_memerror` needs the GVL (Ruby v4.0.10 `gc.c:5096-5121`),
        // which every caller holds, as a method magnus calls does. It raises
        // Ruby's `NoMemoryError` with `longjmp`, which `protect` catches,
        // skipping only this closure, which owns nothing.
        #[allow(unsafe_code)]
        unsafe {
            rb_sys::rb_memerror()
        }
    });
    raised
        .err()
        .unwrap_or_else(|| unreachable!("rb_memerror always raises"))
}

/// A copy of `source`'s bytes that Rust owns.
pub fn owned_bytes(ruby: &Ruby, source: RString) -> Result<Vec<u8>, Error> {
    let raw = source.as_raw();
    let mut buffer = reserved(ruby, || source.len())?;
    // SAFETY: as in `binary_copy`, magnus asks that Ruby neither free nor
    // change `source` while the slice lives. Nothing runs between the borrow
    // and the copy but the copy into a buffer already as long as it.
    #[allow(unsafe_code)]
    buffer.extend_from_slice(unsafe { source.as_slice() });
    rb_sys::rb_gc_guard!(raw);
    Ok(buffer)
}

/// A copy of `source` that Rust owns, as UTF-8: `source` itself where its
/// bytes are UTF-8 already, and otherwise what Ruby converts it to, raising
/// `EncodingError` where it cannot. It refuses what magnus's conversion to
/// `String` refuses, with magnus's message (`RString::to_string`, magnus
/// 0.9.4 `src/r_string.rs:1197-1224`, `:1276-1285`).
pub fn owned_text(ruby: &Ruby, source: RString) -> Result<String, Error> {
    // SAFETY: `test_as_str` looks at `source`'s bytes and answers a borrow
    // of them; the borrow ends here, before anything else runs.
    #[allow(unsafe_code)]
    let utf8 = if unsafe { source.test_as_str() }.is_some() {
        source
    } else {
        source.conv_enc(ruby.utf8_encoding())?
    };
    let raw = utf8.as_raw();
    // SAFETY: as above; `as_str` answers the error magnus raises for bytes
    // that are not UTF-8, and its borrow ends here.
    #[allow(unsafe_code)]
    unsafe { utf8.as_str() }?;
    let buffer = owned_bytes(ruby, utf8)?;
    rb_sys::rb_gc_guard!(raw);
    String::from_utf8(buffer)
        .map_err(|error| Error::new(ruby.exception_encoding_error(), error.to_string()))
}

/// A new Array of `values`.
pub fn array(ruby: &Ruby, values: &[magnus::Value]) -> Result<RArray, Error> {
    protected(|| ruby.ary_new_from_values(values))
}

/// A new Array of a new UTF-8 String for each of `texts`.
pub fn utf8_array(ruby: &Ruby, texts: &[impl AsRef<str>]) -> Result<RArray, Error> {
    let array = protected(|| ruby.ary_new_capa(texts.len()))?;
    let raw = array.as_raw();
    for text in texts {
        array.push(utf8_str(ruby, text.as_ref())?)?;
    }
    rb_sys::rb_gc_guard!(raw);
    Ok(array)
}

/// A new UTF-8 String of `value`'s `Debug` text, as `{:?}` formats it,
/// which Ruby allocates as Rust formats it.
pub fn debug_str(ruby: &Ruby, value: &impl fmt::Debug) -> Result<RString, Error> {
    let mut appender = Appender::new(ruby)?;
    // A `Debug` that fails on its own, which `format!` would panic for, ends
    // the text where it failed.
    let _ = fmt::write(&mut appender, format_args!("{value:?}"));
    appender.finish()
}

/// A `fmt::Write` that appends what it is given to a Ruby String, gathered
/// into pieces of up to `CHUNK` bytes, so a long text costs few calls into
/// Ruby. The first exception Ruby raises is kept: every later write fails
/// without calling Ruby, and `finish` raises it, as idna's sink does
/// (`gems/idna/docs/contributors/design.md`, "Sinks").
struct Appender {
    target: RString,
    pending: [u8; CHUNK],
    used: usize,
    failure: Option<Error>,
}

impl Appender {
    fn new(ruby: &Ruby) -> Result<Self, Error> {
        Ok(Self {
            target: utf8_str(ruby, "")?,
            pending: [0; CHUNK],
            used: 0,
            failure: None,
        })
    }

    /// Hands Ruby the bytes gathered so far.
    fn flush(&mut self) -> fmt::Result {
        let (target, gathered) = (self.target, &self.pending[..self.used]);
        self.used = 0;
        match protected(|| {
            target.cat(gathered);
            target
        }) {
            Ok(_) => Ok(()),
            Err(error) => {
                self.failure = Some(error);
                Err(fmt::Error)
            }
        }
    }

    /// The String, or the first exception Ruby raised while it grew.
    fn finish(mut self) -> Result<RString, Error> {
        if self.failure.is_none() {
            let _ = self.flush();
        }
        let raw = self.target.as_raw();
        let result = self.failure.map_or(Ok(self.target), Err);
        rb_sys::rb_gc_guard!(raw);
        result
    }
}

impl fmt::Write for Appender {
    /// Gathers `piece`. A character may span two of Ruby's appends, since
    /// the String is whole only once `finish` has run.
    fn write_str(&mut self, piece: &str) -> fmt::Result {
        if self.failure.is_some() {
            return Err(fmt::Error);
        }
        let mut rest = piece.as_bytes();
        while !rest.is_empty() {
            if self.used == CHUNK {
                self.flush()?;
            }
            let room = (CHUNK - self.used).min(rest.len());
            let (now, later) = rest.split_at(room);
            self.pending[self.used..self.used + room].copy_from_slice(now);
            self.used += room;
            rest = later;
        }
        Ok(())
    }
}

/// A new UTF-8 String of `value`'s `Display` text, as `{}` formats it,
/// which Ruby allocates as Rust formats it (`debug_str` says how).
pub fn display_str(ruby: &Ruby, value: &impl fmt::Display) -> Result<RString, Error> {
    let mut appender = Appender::new(ruby)?;
    let _ = fmt::write(&mut appender, format_args!("{value}"));
    appender.finish()
}

/// A new Array with room for `len` items, of what `make` answers for each
/// of `items`, which Ruby grows one item at a time, so no Rust container
/// holds a Ruby object.
pub fn array_of<T>(
    ruby: &Ruby,
    len: usize,
    items: impl IntoIterator<Item = T>,
    mut make: impl FnMut(T) -> Result<magnus::Value, Error>,
) -> Result<RArray, Error> {
    let array = protected(|| ruby.ary_new_capa(len))?;
    let raw = array.as_raw();
    for item in items {
        array.push(make(item)?)?;
    }
    rb_sys::rb_gc_guard!(raw);
    Ok(array)
}

/// The error a writer here answers when Ruby could not take what it was
/// given. The exception Ruby raised is kept beside it and raised in its place.
fn refused() -> io::Error {
    io::ErrorKind::Other.into()
}

impl io::Write for Appender {
    /// Gathers `bytes`, as `fmt::Write::write_str` gathers text: time's
    /// formatters write bytes, which are not always UTF-8.
    fn write(&mut self, bytes: &[u8]) -> io::Result<usize> {
        if self.failure.is_some() {
            return Err(refused());
        }
        let mut rest = bytes;
        while !rest.is_empty() {
            if self.used == CHUNK {
                self.flush().map_err(|_| refused())?;
            }
            let room = (CHUNK - self.used).min(rest.len());
            let (now, later) = rest.split_at(room);
            self.pending[self.used..self.used + room].copy_from_slice(now);
            self.used += room;
            rest = later;
        }
        Ok(bytes.len())
    }

    fn flush(&mut self) -> io::Result<()> {
        Ok(())
    }
}

/// A new UTF-8 String of the bytes `write` writes to the writer it is
/// given, which Ruby allocates as time writes them, and what `write`
/// answered. The first exception Ruby raised while the String grew is
/// raised instead, once `write` has returned.
pub fn written_text<T>(
    ruby: &Ruby,
    write: impl FnOnce(&mut dyn io::Write) -> T,
) -> Result<(RString, T), Error> {
    let mut appender = Appender::new(ruby)?;
    let answer = write(&mut appender);
    appender.finish().map(|text| (text, answer))
}

/// A writer that makes a binary String of each `write` call it gets and
/// pushes it onto a Ruby Array, which this struct holds on the stack. The
/// first exception Ruby raises is kept: every later write fails without
/// calling Ruby.
struct Pieces<'a> {
    ruby: &'a Ruby,
    array: RArray,
    failure: Option<Error>,
}

impl io::Write for Pieces<'_> {
    fn write(&mut self, bytes: &[u8]) -> io::Result<usize> {
        if self.failure.is_some() {
            return Err(refused());
        }
        match binary_str(self.ruby, bytes).and_then(|piece| self.array.push(piece)) {
            Ok(()) => Ok(bytes.len()),
            Err(error) => {
                self.failure = Some(error);
                Err(refused())
            }
        }
    }

    fn flush(&mut self) -> io::Result<()> {
        Ok(())
    }
}

/// A new Array of a new binary String for each `write` call `write` makes
/// on the writer it is given, and what `write` answered. The first
/// exception Ruby raised while the Array grew is raised instead, once
/// `write` has returned.
pub fn written_pieces<T>(
    ruby: &Ruby,
    write: impl FnOnce(&mut dyn io::Write) -> T,
) -> Result<(RArray, T), Error> {
    let pieces = protected(|| ruby.ary_new())?;
    let raw = pieces.as_raw();
    let mut sink = Pieces {
        ruby,
        array: pieces,
        failure: None,
    };
    let answer = write(&mut sink);
    rb_sys::rb_gc_guard!(raw);
    sink.failure.map_or(Ok((pieces, answer)), Err)
}

#[cfg(test)]
mod tests {
    use super::fits;

    extern "C" fn long_length(_: *const std::ffi::c_char, _: i32) -> rb_sys::VALUE {
        0
    }

    extern "C" fn wide_length(_: *const std::ffi::c_char, _: i64) -> rb_sys::VALUE {
        0
    }

    /// A 32-bit length, as Ruby 4.0's `long` on Windows, takes `2**31 - 1`
    /// bytes and no more; a 64-bit one takes that and more.
    #[test]
    fn a_length_fits_the_type_ruby_declares() {
        assert!(fits(long_length, (1 << 31) - 1));
        assert!(!fits(long_length, 1 << 31));
        assert!(fits(wide_length, 1 << 31));
    }
}
