// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The native half of ferro-url: Ruby bindings for url 2.5.9 and the
//! `form_urlencoded` 1.2.3 it re-exports.
//!
//! Ruby owns the public API (`lib/ferro/url`). The functions here live on
//! `Ferro::Url::Native`, a private module, beside `Native::Url`, which owns
//! a `url::Url`, `Native::OpaqueOrigin`, and `form_urlencoded`'s iterators
//! `Native::Parse` and `Native::ByteSerialize` (`iter.rs`). A host crosses
//! as `[variant, value]` and an origin as `[variant, ...]` (`values.rs`).
//!
//! Three rules hold for every function:
//!
//! - A panic never reaches magnus, which would turn it into Ruby's
//!   uncatchable `fatal` (magnus 0.9.4 `src/error.rs:295-299`). Every call
//!   into url runs under `catch_unwind` and raises `Ferro::Url::Error`
//!   instead (`gems/url/docs/contributors/design.md`, "Inputs url panics on").
//! - Nothing of Ruby's is touched while a `Url`'s lock is held: no method
//!   call, no allocation, no class lookup. Work under the lock returns Rust
//!   values and a Rust `Failure`, and Ruby values and exceptions are built
//!   only once the lock is released (`gems/url/docs/contributors/design.md`,
//!   "Nothing of Ruby's under a Url's lock"). A Ruby call can switch threads
//!   or start a garbage collection, and another thread or Ractor waiting for
//!   the same lock would then hold up the whole VM.
//! - Only `socket_addrs` releases the GVL (`gvl.rs`).

// ferro-runtime's shared library holds the magnus and rb-sys this crate
// calls (docs/contributors/adr/007.md). Rust loads a dependency only where
// the code names it, and without this line rustc would link copies of
// magnus and rb-sys into the extension instead; with it, every crate the
// library holds is linked through the library. The Rust tests leave it
// out: the library leaves Ruby's C API for the Ruby process that loads it
// to supply, and a test executable is no Ruby process, so they link
// magnus and rb-sys as every other gem's tests do and call no Ruby.
#[cfg(not(test))]
extern crate ferro_runtime_core;

mod copy;
mod form;
mod gvl;
mod iter;
#[cfg(feature = "test-hooks")]
mod lengths;
mod native_url;
mod values;

use std::any::Any;
use std::fmt::{Debug, Display};
use std::hash::{DefaultHasher, Hash, Hasher};
use std::panic::{self, AssertUnwindSafe};

use magnus::{function, prelude::*, Error, ExceptionClass, RModule, RString, Ruby, Value};

use crate::iter::NativeParse;
use crate::native_url::NativeUrl;

/// A panic inside url, with its message.
#[derive(Debug, PartialEq, Eq)]
pub(crate) struct Panic(pub String);

/// What url's `to_u32(..).unwrap()` panics with for a URL of 4 GiB or more
/// (url 2.5.9 `src/parser.rs:1751-1757`; `src/lib.rs:1610`, `:1646`, and
/// the rest): std's text for `unwrap` on an `Err`, with the `Debug` of url's
/// `ParseError::Overflow`.
const OVERFLOW: &str = "called `Result::unwrap()` on an `Err` value: Overflow";

impl Panic {
    /// The panic url's `to_u32(..).unwrap()` raises for a URL of 4 GiB or
    /// more, for a change the gem finds has left one that long
    /// (`native_url.rs`, `change_or_restore`).
    pub(crate) fn overflow() -> Self {
        Self(OVERFLOW.to_owned())
    }

    /// url's `ParseError` that this panic stands for, known by its whole
    /// message: `Overflow`, for a change whose result is 4 GiB or more,
    /// which no check before the call can foresee
    /// (`gems/url/docs/contributors/design.md`, "Inputs url panics on").
    pub(crate) fn parse_error(&self) -> Option<url::ParseError> {
        (self.0 == OVERFLOW).then_some(url::ParseError::Overflow)
    }

    /// The exception this panic raises: url's `ParseError` where
    /// `parse_error` names one, else `Error`, as "url panicked: <message>".
    pub(crate) fn into_error(self, ruby: &Ruby) -> Error {
        self.parse_error().map_or_else(
            || error(ruby, panicked(&self)),
            |parse| values::parse_error(ruby, parse),
        )
    }
}

/// Runs `operation`, catching a panic.
pub(crate) fn capture<T>(operation: impl FnOnce() -> T) -> Result<T, Panic> {
    panic::catch_unwind(AssertUnwindSafe(operation)).map_err(|payload| panic_of(&payload))
}

/// `value`'s `Debug` text, formatted under `catch_unwind`.
pub(crate) fn debug_text<T: Debug + ?Sized>(value: &T) -> Result<String, Panic> {
    capture(|| format!("{value:?}"))
}

/// `value`'s `Display` text, formatted under `catch_unwind`.
pub(crate) fn display_text<T: Display + ?Sized>(value: &T) -> Result<String, Panic> {
    capture(|| value.to_string())
}

/// A copy of `value`, as its `Clone` makes one, under `catch_unwind`.
pub(crate) fn cloned<T: Clone>(value: &T) -> Result<T, Panic> {
    capture(|| value.clone())
}

/// Whether `left` and `right` are equal by their `PartialEq`, under
/// `catch_unwind`.
pub(crate) fn equal<T: PartialEq + ?Sized>(left: &T, right: &T) -> Result<bool, Panic> {
    capture(|| left == right)
}

/// `value`'s `Hash`, through std's default hasher, whose keys are fixed so
/// that equal values hash alike, under `catch_unwind`.
pub(crate) fn hashed<T: Hash + ?Sized>(value: &T) -> Result<u64, Panic> {
    capture(|| {
        let mut hasher = DefaultHasher::new();
        value.hash(&mut hasher);
        hasher.finish()
    })
}

/// The panic a caught payload carries.
pub(crate) fn panic_of(payload: &Box<dyn Any + Send>) -> Panic {
    Panic(panic_message(payload.as_ref()))
}

/// The message a panic carried, worded as Rust's default panic hook words
/// a payload that is not a string.
fn panic_message(payload: &(dyn Any + Send)) -> String {
    payload
        .downcast_ref::<&str>()
        .map(|message| (*message).to_owned())
        .or_else(|| payload.downcast_ref::<String>().cloned())
        .unwrap_or_else(|| "Box<dyn Any>".to_owned())
}

/// The message of the `Error` a panic raises
/// (`docs/contributors/design/translation.md`, the error rule).
pub(crate) fn panicked(panic: &Panic) -> String {
    format!("url panicked: {}", panic.0)
}

/// The message of the `Error` a `Result<_, ()>` raises
/// (`docs/contributors/design/translation.md`, the `Result<T, ()>` row):
/// `url::Url::set_port returned Err(())`.
pub(crate) fn unit_error(function: &str) -> String {
    format!("{function} returned Err(())")
}

/// The class at `path` under `Ferro::Url`, such as `Error` or
/// `ParseError::EmptyHost`. Each step calls Ruby's `const_get` on a plain
/// `Value`, since magnus converts a constant to an `RModule` only when it
/// is a module, and `ParseError` is a class (magnus 0.9.4
/// `src/module.rs:90-95`, `:208-219`).
pub(crate) fn class(ruby: &Ruby, path: &str) -> Result<ExceptionClass, Error> {
    let root: Value = ruby
        .class_object()
        .const_get::<_, RModule>("Ferro")?
        .const_get("Url")?;
    let found = path.split("::").try_fold(root, |namespace, name| {
        namespace.funcall::<_, _, Value>("const_get", (name, false))
    })?;
    ExceptionClass::try_convert(found)
}

/// A Ruby exception of the class at `path` with `message`.
pub(crate) fn raise(ruby: &Ruby, path: &str, message: impl Into<String>) -> Error {
    match class(ruby, path) {
        Ok(class) => Error::new(class, message.into()),
        Err(error) => error,
    }
}

/// `Ferro::Url::Error` with `message`.
pub(crate) fn error(ruby: &Ruby, message: impl Into<String>) -> Error {
    raise(ruby, "Error", message)
}

/// A failure from work done under a `Url`'s lock, in Rust values only, so
/// the Ruby exception is built after the lock is released.
#[derive(Debug, PartialEq, Eq)]
pub(crate) enum Failure {
    /// url's `ParseError`.
    Parse(url::ParseError),
    /// url's `Err(())`, from the function named.
    Unit(&'static str),
    /// `Ferro::Url::Error` with this message.
    Message(String),
    /// A panic inside url.
    Panic(Panic),
}

impl Failure {
    /// The Ruby exception, which may look up classes and allocate.
    pub(crate) fn into_error(self, ruby: &Ruby) -> Error {
        match self {
            Self::Parse(failure) => values::parse_error(ruby, failure),
            Self::Unit(function) => error(ruby, unit_error(function)),
            Self::Message(message) => error(ruby, message),
            Self::Panic(panic) => panic.into_error(ruby),
        }
    }
}

/// Runs `operation` under `catch_unwind`, raising `Error` for a panic.
pub(crate) fn guarded<T>(
    ruby: &Ruby,
    operation: impl FnOnce() -> Result<T, Error>,
) -> Result<T, Error> {
    capture(operation).unwrap_or_else(|panic| Err(panic.into_error(ruby)))
}

/// The Ruby `Ferro::Url::Native::NoClone`, which a Ruby `PathSegmentsMut`
/// and `Serializer` hold because url's and `form_urlencoded`'s types have
/// no `Clone`. It holds nothing and has no Marshal hook, so Ruby 4.1, which
/// copies a plain object for another Ractor field by field, refuses the
/// object that holds it, as the translation table's Ractor row has it, and
/// Marshal refuses it too (`gems/url/docs/contributors/design.md`,
/// "Ractors").
#[magnus::wrap(class = "Ferro::Url::Native::NoClone", free_immediately, size)]
struct NoClone;

/// `Native.binary_copy`: a new binary String with the bytes of `bytes`,
/// for Ruby to freeze. Ruby's own copies of a whole String (`String.new`
/// with an encoding on Ruby's master since 14285dee21, `String#b`,
/// `String#byteslice`, `String#replace`, and `dup` of a String subclass)
/// reach `str_replace_shared_without_enc`, which adds `len + termlen` in
/// `rb_len_t` to compare it with the embedded capacity (`string.c:1537-1548`
/// at fa7fcd4952, `:1470-1481` at v4.0.10). Where `rb_len_t` is a 32-bit
/// `long`, as on Windows built with MinGW, the sum overflows for a String of
/// `2**31 - 1` bytes, and Ruby copies it into an embedded slot and crashes.
/// `rb_str_new` sizes its buffer with `rb_xmalloc_mul_add_mul` in `size_t`
/// (`str_enc_new`, `string.c:1099-1143` at fa7fcd4952, `:1071-1115` at
/// v4.0.10), so it copies any length.
fn binary_copy(ruby: &Ruby, bytes: RString) -> RString {
    ruby.str_from_slice(&bytes.to_bytes())
}

/// `Native.slice_bytes`: a new binary String with the `length` bytes of
/// `bytes` from `start`, which `String#byteslice` cannot make of a String of
/// `2**31 - 1` bytes where Ruby's lengths are 32 bits, for the reason
/// `binary_copy` gives: it shares the whole String (`string.c:3295-3330` at
/// fa7fcd4952). A range past the end of `bytes` is a `RangeError`, not a
/// panic.
fn slice_bytes(ruby: &Ruby, bytes: RString, start: usize, length: usize) -> Result<RString, Error> {
    let bytes = bytes.to_bytes();
    start
        .checked_add(length)
        .and_then(|end| bytes.get(start..end))
        .map(|slice| ruby.str_from_slice(slice))
        .ok_or_else(|| {
            Error::new(
                ruby.exception_range_error(),
                "slice is past the end of the String",
            )
        })
}

/// A new `NoClone`.
const fn no_clone() -> NoClone {
    NoClone
}

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    // SAFETY: Ruby asks a Ractor-safe extension to share no unshareable
    // object between Ractors and to be thread-safe, along with the libraries
    // it calls (doc/extension.rdoc:2207-2286 at Ruby v4.0.1). This crate
    // keeps no Ruby value in a static except magnus's class lookups, and
    // classes are shareable (extension.rdoc:2239-2240). url's one static is
    // the atomic counter behind `Origin::new_opaque` (url 2.5.9
    // src/origin.rs:67-71). The wrapped types are a `Mutex` over a `Url`,
    // which is `Send` and `Sync`, and an `OpaqueOrigin`, a number no method
    // changes, so sharing either frozen is sound. The iterators sit behind a
    // `Mutex` too and are never frozen, so Ruby never shares them. The
    // `Snapshot` that carries a `Url` or `Parse` to another Ractor on Ruby
    // 4.1 is shared, and sound to share: it holds a clone of `Send` and
    // `Sync` Rust data that nothing changes after it is made, frozen
    // (`copy.rs`). The
    // crate's own statics, `gvl.rs`'s counter and switch and the tests' hold
    // on lookups in `native_url.rs`, are atomics and a `Mutex` with a
    // `Condvar` over a `bool`, and hold no Ruby value; so do the `OnceLock`s
    // of the placeholder `Url` and `Parse`, set once as `init` begins. `NoClone` holds
    // nothing. The unblocking
    // function `gvl.rs` gives Ruby may run on another Ractor's thread, and
    // only sends a message on a channel of Rust values; the lookup thread
    // touches nothing of Ruby's. Every other value a function touches is an
    // argument, which Ruby guarantees is the calling Ractor's own or
    // shareable (extension.rdoc:2260-2261).
    // `rb_ext_ractor_safe` takes a plain flag, called from `Init_` as
    // extension.rdoc:2218-2220 asks.
    #[allow(unsafe_code)]
    unsafe {
        rb_sys::rb_ext_ractor_safe(true);
    }

    // Ruby 4.1's allocators clone these, since an allocator has no way to
    // raise (gems/url/docs/contributors/design.md, "Ractors").
    native_url::prepare().map_err(|panic| panic.into_error(ruby))?;
    iter::prepare().map_err(|panic| panic.into_error(ruby))?;

    let url = ruby.define_module("Ferro")?.define_module("Url")?;
    let native = url.define_module("Native")?;
    // Ruby allocates neither of these itself: the functions below make them,
    // so a panic while building one is caught.
    native
        .define_class("OpaqueOrigin", ruby.class_object())?
        .undef_default_alloc_func();
    native
        .define_class("ByteSerialize", ruby.class_object())?
        .undef_default_alloc_func();
    native
        .define_class("NoClone", ruby.class_object())?
        .undef_default_alloc_func();
    native.define_singleton_method("no_clone", function!(no_clone, 0))?;
    native.define_singleton_method("binary_copy", function!(binary_copy, 1))?;
    native.define_singleton_method("slice_bytes", function!(slice_bytes, 3))?;
    // Ruby 4.1 does, for the copy of a `Url` or `Parse` it sends to another
    // Ractor: it allocates one and loads the copy into it (`copy.rs`).
    copy::define(ruby, native)?;
    copy::define_hooks!(native.define_class("Url", ruby.class_object())?, NativeUrl);
    copy::define_hooks!(
        native.define_class("Parse", ruby.class_object())?,
        NativeParse
    );

    native_url::define(native)?;
    values::define(native)?;
    form::define(native)?;
    iter::define(native)?;

    // Resolve magnus's lazy class lookup for each wrapped type now, on the
    // main Ractor. It is a OnceLock: two Ractors wrapping their first object
    // at once would race to fill it, and the loser would block in the lock,
    // holding its Ractor's GVL, while the winner looks the class up, which
    // allocates and may wait at a GC barrier for that same Ractor
    // (docs/contributors/design/translation.md, "Ractors").
    let _ = <NativeUrl as magnus::TypedData>::class(ruby);
    let _ = <NativeParse as magnus::TypedData>::class(ruby);
    let _ = <iter::NativeByteSerialize as magnus::TypedData>::class(ruby);
    let _ = <values::NativeOpaqueOrigin as magnus::TypedData>::class(ruby);
    let _ = <copy::Snapshot as magnus::TypedData>::class(ruby);
    let _ = <NoClone as magnus::TypedData>::class(ruby);
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::{
        capture, cloned, debug_text, display_text, equal, hashed, panicked, unit_error, Panic,
    };
    use std::fmt::{self, Debug, Display, Formatter};
    use std::hash::{Hash, Hasher};

    #[test]
    fn capture_passes_values_through() {
        assert_eq!(capture(|| 7), Ok(7));
    }

    #[test]
    fn capture_turns_panics_into_their_messages() {
        assert_eq!(
            capture::<()>(|| panic!("boom")),
            Err(Panic("boom".to_owned()))
        );
        let built = capture::<()>(|| {
            panic!(
                "{} {}",
                std::hint::black_box("bad"),
                std::hint::black_box(7)
            )
        });
        assert_eq!(built, Err(Panic("bad 7".to_owned())));
        let other = capture::<()>(|| std::panic::panic_any(7_u8));
        assert_eq!(other, Err(Panic("Box<dyn Any>".to_owned())));
    }

    /// A value whose `Debug`, `Display`, `Clone`, `PartialEq`, and `Hash`
    /// panic, in place of a url type that does: none of url's does for any
    /// value, so no real one can drive the wrappers.
    struct Panics;

    impl Debug for Panics {
        fn fmt(&self, _: &mut Formatter<'_>) -> fmt::Result {
            panic!("debug")
        }
    }

    impl Display for Panics {
        fn fmt(&self, _: &mut Formatter<'_>) -> fmt::Result {
            panic!("display")
        }
    }

    impl Clone for Panics {
        fn clone(&self) -> Self {
            panic!("clone")
        }
    }

    impl PartialEq for Panics {
        fn eq(&self, _: &Self) -> bool {
            panic!("eq")
        }
    }

    impl Hash for Panics {
        fn hash<H: Hasher>(&self, _: &mut H) {
            panic!("hash")
        }
    }

    #[test]
    fn the_wrappers_return_a_panic_in_the_impl_rather_than_unwind() {
        assert_eq!(debug_text(&Panics), Err(Panic("debug".to_owned())));
        assert_eq!(display_text(&Panics), Err(Panic("display".to_owned())));
        assert_eq!(cloned(&Panics).err(), Some(Panic("clone".to_owned())));
        assert_eq!(equal(&Panics, &Panics), Err(Panic("eq".to_owned())));
        assert_eq!(hashed(&Panics), Err(Panic("hash".to_owned())));
    }

    #[test]
    fn the_wrappers_answer_what_the_impl_answers() {
        let error = url::ParseError::EmptyHost;
        assert_eq!(debug_text(&error), Ok("EmptyHost".to_owned()));
        assert_eq!(display_text(&error), Ok("empty host".to_owned()));
        let opaque = url::Origin::new_opaque();
        assert_eq!(cloned(&opaque), Ok(opaque.clone()));
        assert_eq!(equal(&opaque, &opaque.clone()), Ok(true));
        assert_eq!(equal(&opaque, &url::Origin::new_opaque()), Ok(false));
        assert_eq!(hashed(&opaque), hashed(&opaque.clone()));
    }

    #[test]
    fn only_urls_overflow_panic_stands_for_a_parse_error() {
        let text = "called `Result::unwrap()` on an `Err` value: Overflow";
        let overflow = Panic(text.to_owned());
        assert_eq!(overflow.parse_error(), Some(url::ParseError::Overflow));
        assert_eq!(Panic("boom".to_owned()).parse_error(), None);
        assert_eq!(Panic(format!("{text}!")).parse_error(), None);
        assert_eq!(
            Panic(text.replace("Overflow", "EmptyHost")).parse_error(),
            None
        );
    }

    #[test]
    fn messages_read_as_urls() {
        assert_eq!(panicked(&Panic("boom".to_owned())), "url panicked: boom");
        assert_eq!(
            unit_error("url::Url::set_port"),
            "url::Url::set_port returned Err(())"
        );
    }
}
