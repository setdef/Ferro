// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The native half of ferro-idna: Ruby bindings for idna 1.1.0.
//!
//! Ruby owns the public API (`lib/ferro/idna`). The functions here live on
//! `Ferro::Idna::Native`, a private module, beside `Native::AsciiDenyList`,
//! which holds one of idna's deny lists. Enum values cross as their
//! variant names.
//!
//! No panic reaches magnus, which would turn it into Ruby's uncatchable
//! `fatal` (magnus 0.9.4 `src/error.rs:295-299`): every call into idna
//! runs under `catch_unwind` and raises `Ferro::Idna::Error` instead, and
//! the inputs idna is known to panic on are refused first, but for the
//! panic a sink's failed write can cause, which raises what the write
//! raised (`docs/contributors/design/translation.md`, the error rule).

mod callback;
mod deprecated;
mod uts46;

use std::any::Any;
use std::cell::Cell;
use std::fmt::Debug;
use std::panic::{self, AssertUnwindSafe};

use magnus::{function, prelude::*, Error, ExceptionClass, RArray, RModule, Ruby, Value};

/// A panic inside idna, with its message.
#[derive(Debug, PartialEq, Eq)]
pub(crate) struct Panic(pub String);

impl Panic {
    /// The `Error` this panic raises, as "idna panicked: <message>".
    pub(crate) fn into_error(self, ruby: &Ruby) -> Error {
        let (path, message) = panic_exception(&self);
        raise(ruby, path, message)
    }
}

/// Runs `operation`, catching a panic.
pub(crate) fn capture<T>(operation: impl FnOnce() -> T) -> Result<T, Panic> {
    panic::catch_unwind(AssertUnwindSafe(operation)).map_err(|payload| panic_of(&payload))
}

thread_local! {
    /// Whether a sink has failed a write of idna's on this thread since
    /// `quietly` began, so the panic idna may make of it is expected and
    /// caught, and the hook stays silent (`callback::Sink`).
    static QUIET: Cell<bool> = const { Cell::new(false) };
}

/// Keeps the hook silent until `quietly` returns. A sink calls it as it
/// fails a write, and runs no Ruby code after it, so nothing else on this
/// thread can panic before idna returns but idna, with
/// `uts46::FAILED_PUNYCODE_WRITE`.
pub(crate) fn hush() {
    QUIET.with(|quiet| quiet.set(true));
}

/// Runs `operation`, catching a panic, which the hook `init` installs
/// prints as Rust's default hook would unless `hush` came first. Each
/// extension links its own copy of std, so the hook governs this gem's
/// panics only.
pub(crate) fn quietly<T>(operation: impl FnOnce() -> T) -> Result<T, Panic> {
    let result = capture(operation);
    QUIET.with(|quiet| quiet.set(false));
    result
}

/// Installs a panic hook that defers to the previous one unless `hush`
/// came first in a call `quietly` runs.
fn install_quiet_hook() {
    let previous = panic::take_hook();
    panic::set_hook(Box::new(move |info| {
        if !QUIET.with(Cell::get) {
            previous(info);
        }
    }));
}

/// `value`'s `Debug` text, formatted under `catch_unwind`.
pub(crate) fn debug_text<T: Debug + ?Sized>(value: &T) -> Result<String, Panic> {
    capture(|| format!("{value:?}"))
}

/// Whether `left` and `right` are equal by their `PartialEq`, under
/// `catch_unwind`.
pub(crate) fn equal<T: PartialEq + ?Sized>(left: &T, right: &T) -> Result<bool, Panic> {
    capture(|| left == right)
}

/// The value `T`'s `Default` makes, under `catch_unwind`.
pub(crate) fn defaulted<T: Default>() -> Result<T, Panic> {
    capture(T::default)
}

/// The panic a caught payload carries.
fn panic_of(payload: &Box<dyn Any + Send>) -> Panic {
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
    format!("idna panicked: {}", panic.0)
}

/// The class at `path` under `Ferro::Idna`, such as `Errors` or
/// `Uts46::ProcessingError::ValidityError`.
///
/// The walk calls `const_get` on plain values. magnus's `RModule` refuses
/// a class (magnus 0.9.4 `src/module.rs:85-86`, `:208-218`), so a walk
/// through it would stop at the first nested class and never reach
/// `Uts46::ProcessingError::ValidityError`.
pub(crate) fn class(ruby: &Ruby, path: &str) -> Result<ExceptionClass, Error> {
    let root: Value = ruby
        .class_object()
        .const_get::<_, RModule>("Ferro")?
        .const_get("Idna")?;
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

/// `Errors`, idna's one error, with its `Display` text (`src/lib.rs:80-84`).
pub(crate) fn errors(ruby: &Ruby, error: &idna::Errors) -> Error {
    raise(ruby, "Errors", error.to_string())
}

/// The class a caught panic raises, under `Ferro::Idna`: the gem's base
/// `Error`, never the crate's `Errors`, which idna's own results raise
/// (`docs/contributors/design/translation.md`, the error rule).
pub(crate) const PANIC_CLASS: &str = "Error";

/// `Errors`' `Debug` text (`src/lib.rs:64`), formatted by Rust so Ruby's
/// `Errors#debug` cannot drift from it, or the panic its `Default` or
/// `Debug` raised.
pub(crate) fn errors_debug_text() -> Result<String, Panic> {
    debug_text(&defaulted::<idna::Errors>()?)
}

/// `Errors#debug`: `errors_debug_text`, raising `Error` for a panic.
fn errors_debug(ruby: &Ruby) -> Result<String, Error> {
    errors_debug_text().map_err(|panic| panic.into_error(ruby))
}

/// What the three methods of std's `Error` answer for `error`, each error
/// as its `Display` text. `description` and `cause` are deprecated, and
/// bound all the same, as the translation table's row for std's `Error`
/// has it.
#[allow(deprecated)]
fn std_answers(error: &dyn std::error::Error) -> (String, Option<String>, Option<String>) {
    (
        error.description().to_owned(),
        error.source().map(ToString::to_string),
        error.cause().map(ToString::to_string),
    )
}

/// What std's `Error` answers for `Errors`: `description`, then `source`
/// and `cause`, which are `nil` where idna's impls keep the trait's
/// defaults, as its empty `impl Error for Errors {}` do (`src/lib.rs:75`,
/// `:78`). An answer that is an error raises the gem's base `Error`, since
/// the gem has no Ruby value for one.
fn errors_std(ruby: &Ruby) -> Result<RArray, Error> {
    let (description, source, cause) = defaulted::<idna::Errors>()
        .and_then(|errors| capture(|| std_answers(&errors)))
        .map_err(|panic| panic.into_error(ruby))?;
    if let Some(held) = source.or(cause) {
        return Err(raise(
            ruby,
            PANIC_CLASS,
            format!("idna's Errors answered an error the gem has no Ruby value for: {held}"),
        ));
    }
    Ok(ruby.ary_new_from_values(&[
        ruby.str_new(&description).as_value(),
        ruby.qnil().as_value(),
        ruby.qnil().as_value(),
    ]))
}

/// The class path and message of the exception a caught panic raises.
pub(crate) fn panic_exception(panic: &Panic) -> (&'static str, String) {
    (PANIC_CLASS, panicked(panic))
}

/// Runs `operation` under `catch_unwind`, raising `Error` for a panic.
pub(crate) fn guarded<T>(
    ruby: &Ruby,
    operation: impl FnOnce() -> Result<T, Error>,
) -> Result<T, Error> {
    capture(operation).unwrap_or_else(|panic| Err(panic.into_error(ruby)))
}

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    // SAFETY: Ruby asks a Ractor-safe extension to share no unshareable
    // object between Ractors and to be thread-safe, along with the libraries
    // it calls (doc/extension.rdoc:2207-2286 at Ruby v4.0.1). This crate
    // keeps no Ruby value in a static except magnus's class lookups, and
    // classes are shareable (extension.rdoc:2239-2240). idna keeps no
    // mutable state: `Uts46::new` reads ICU4X's compiled data, immutable
    // statics (idna 1.1.0 src/uts46.rs:500-508). The one wrapped type,
    // `Native::AsciiDenyList`, holds a `Copy` value no method changes, so
    // sharing it frozen is sound. Every other value a function touches is
    // an argument, which Ruby guarantees is the calling Ractor's own or
    // shareable (extension.rdoc:2260-2261). `rb_ext_ractor_safe` takes a
    // plain flag, called from `Init_` as extension.rdoc:2218-2220 asks.
    #[allow(unsafe_code)]
    unsafe {
        rb_sys::rb_ext_ractor_safe(true);
    }

    install_quiet_hook();

    let idna = ruby.define_module("Ferro")?.define_module("Idna")?;
    let native = idna.define_module("Native")?;

    // Ruby never allocates a deny list: the functions below make one, so
    // idna's panicking assertions are refused first.
    native
        .define_class("AsciiDenyList", ruby.class_object())?
        .undef_default_alloc_func();
    // Resolve magnus's lazy class lookup now, on the main Ractor. It is a
    // OnceLock: two Ractors wrapping their first deny list at once would race
    // to fill it, and the loser would block in the lock, holding its
    // Ractor's GVL, while the winner looks the class up, which allocates and
    // may wait at a GC barrier for that same Ractor
    // (docs/contributors/design/translation.md, "Ractors").
    let _ = <uts46::DenyList as magnus::TypedData>::class(ruby);
    native.define_singleton_method(
        "ascii_deny_list_new",
        function!(uts46::ascii_deny_list_new, 2),
    )?;
    native.define_singleton_method(
        "ascii_deny_list_constant",
        function!(uts46::ascii_deny_list_constant, 1),
    )?;
    native.define_singleton_method(
        "ascii_deny_list_eq",
        function!(uts46::ascii_deny_list_eq, 2),
    )?;

    native.define_singleton_method(
        "domain_to_ascii_cow",
        function!(uts46::domain_to_ascii_cow, 2),
    )?;
    native.define_singleton_method(
        "domain_to_ascii_from_cow",
        function!(uts46::domain_to_ascii_from_cow, 2),
    )?;
    native.define_singleton_method("domain_to_ascii", function!(uts46::domain_to_ascii, 1))?;
    native.define_singleton_method(
        "domain_to_ascii_strict",
        function!(uts46::domain_to_ascii_strict, 1),
    )?;
    native.define_singleton_method("domain_to_unicode", function!(uts46::domain_to_unicode, 1))?;

    native.define_singleton_method(
        "punycode_decode_to_string",
        function!(uts46::punycode_decode_to_string, 1),
    )?;
    native.define_singleton_method("punycode_decode", function!(uts46::punycode_decode, 1))?;
    native.define_singleton_method(
        "punycode_encode_str",
        function!(uts46::punycode_encode_str, 1),
    )?;
    native.define_singleton_method("punycode_encode", function!(uts46::punycode_encode, 1))?;

    native.define_singleton_method("verify_dns_length", function!(uts46::verify_dns_length, 2))?;
    native.define_singleton_method("uts46_to_ascii", function!(uts46::uts46_to_ascii, 4))?;
    native.define_singleton_method("uts46_to_unicode", function!(uts46::uts46_to_unicode, 3))?;
    native.define_singleton_method(
        "uts46_to_user_interface",
        function!(uts46::uts46_to_user_interface, 4),
    )?;
    native.define_singleton_method("uts46_process", function!(uts46::uts46_process, 6))?;
    native.define_singleton_method("variant_to_i", function!(uts46::variant_to_i, 2))?;

    native.define_singleton_method(
        "config_use_idna_2008_rules",
        function!(deprecated::config_use_idna_2008_rules, 1),
    )?;
    native.define_singleton_method("config_to_ascii", function!(deprecated::config_to_ascii, 2))?;
    native.define_singleton_method(
        "config_to_unicode",
        function!(deprecated::config_to_unicode, 2),
    )?;
    native.define_singleton_method("idna_to_ascii", function!(deprecated::idna_to_ascii, 3))?;
    native.define_singleton_method("idna_to_unicode", function!(deprecated::idna_to_unicode, 3))?;

    native.define_singleton_method("errors_debug", function!(errors_debug, 0))?;
    native.define_singleton_method("errors_std", function!(errors_std, 0))?;
    native.define_singleton_method(
        "processing_success_debug",
        function!(uts46::processing_success_debug, 1),
    )?;
    native.define_singleton_method(
        "processing_error_debug",
        function!(uts46::processing_error_debug, 1),
    )?;
    native.define_singleton_method(
        "processing_error_from_fmt_error",
        function!(uts46::processing_error_from_fmt_error, 0),
    )?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::{
        capture, debug_text, defaulted, equal, errors_debug_text, hush, panic_exception, panicked,
        quietly, std_answers, Panic, QUIET,
    };
    use std::cell::Cell;
    use std::fmt::{self, Debug, Formatter};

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

    /// A value whose `Debug`, `PartialEq`, and `Default` panic, in place of
    /// an idna type that does: none of idna's does for any value, so no
    /// real one can drive the wrappers.
    struct Panics;

    impl Debug for Panics {
        fn fmt(&self, _: &mut Formatter<'_>) -> fmt::Result {
            panic!("debug")
        }
    }

    impl PartialEq for Panics {
        fn eq(&self, _: &Self) -> bool {
            panic!("eq")
        }
    }

    impl Default for Panics {
        fn default() -> Self {
            panic!("default")
        }
    }

    #[test]
    fn the_wrappers_return_a_panic_in_the_impl_rather_than_unwind() {
        assert_eq!(debug_text(&Panics), Err(Panic("debug".to_owned())));
        assert_eq!(equal(&Panics, &Panics), Err(Panic("eq".to_owned())));
        assert_eq!(
            defaulted::<Panics>().err(),
            Some(Panic("default".to_owned()))
        );
    }

    /// idna's two impls of std's `Error` for `Errors` are empty
    /// (`src/lib.rs:75`, `:78`), so it answers the trait's defaults: std's
    /// `description` text, and no source or cause.
    #[test]
    fn errors_answers_the_defaults_of_stds_error() {
        assert_eq!(
            std_answers(&idna::Errors::default()),
            (
                "description() is deprecated; use Display".to_owned(),
                None,
                None
            )
        );
    }

    /// An error that holds another answers it from `source`, and `cause`
    /// follows it, so the gem raises where it has no Ruby value for one.
    #[test]
    fn an_error_with_a_source_answers_it_for_source_and_cause() {
        #[derive(Debug)]
        struct Outer(idna::Errors);
        impl fmt::Display for Outer {
            fn fmt(&self, f: &mut Formatter<'_>) -> fmt::Result {
                write!(f, "outer")
            }
        }
        impl std::error::Error for Outer {
            fn source(&self) -> Option<&(dyn std::error::Error + 'static)> {
                Some(&self.0)
            }
        }
        let (_, source, cause) = std_answers(&Outer(idna::Errors::default()));
        assert_eq!(source.as_deref(), Some("Errors"));
        assert_eq!(cause, source);
    }

    #[test]
    fn the_wrappers_answer_what_the_impl_answers() {
        use idna::uts46::{AsciiDenyList, ProcessingError};
        assert_eq!(
            debug_text(&ProcessingError::ValidityError),
            Ok("ValidityError".to_owned())
        );
        assert_eq!(equal(&AsciiDenyList::URL, &AsciiDenyList::URL), Ok(true));
        assert_eq!(equal(&AsciiDenyList::URL, &AsciiDenyList::STD3), Ok(false));
        assert_eq!(
            defaulted::<idna::Errors>().map(|errors| format!("{errors}")),
            Ok("Errors".to_owned())
        );
    }

    #[test]
    fn a_panic_raises_the_gems_base_error_not_the_crates() {
        let str_panic = capture::<()>(|| panic!("boom")).unwrap_err();
        assert_eq!(
            panic_exception(&str_panic),
            ("Error", "idna panicked: boom".to_owned())
        );
        let string_panic = capture::<()>(|| {
            panic!(
                "{} {}",
                std::hint::black_box("bad"),
                std::hint::black_box(7)
            )
        })
        .unwrap_err();
        assert_eq!(
            panic_exception(&string_panic),
            ("Error", "idna panicked: bad 7".to_owned())
        );
    }

    /// A panic nobody foresaw, later on the same thread, must print: the
    /// flag `hush` sets stays down once `quietly` returns, whether its
    /// operation panicked or not.
    #[test]
    fn quietly_lowers_the_flag_hush_raised() {
        assert_eq!(
            quietly(|| {
                hush();
                panic!("quiet")
            }),
            Err::<(), _>(Panic("quiet".to_owned()))
        );
        assert!(!QUIET.with(Cell::get));

        assert_eq!(quietly(hush), Ok(()));
        assert!(!QUIET.with(Cell::get));
    }

    #[test]
    fn a_panic_reads_as_idnas() {
        assert_eq!(panicked(&Panic("boom".to_owned())), "idna panicked: boom");
    }

    // SPDX-SnippetBegin
    // SPDX-SnippetCopyrightText: 2013-2025 The rust-url developers
    // SPDX-License-Identifier: MIT OR Apache-2.0
    // SPDX-SnippetComment: the Display text of idna 1.1.0's Errors
    //   (src/lib.rs:63-84), which Ruby's Errors copies

    #[test]
    fn errors_displays_its_debug_text() {
        assert_eq!(idna::Errors::default().to_string(), "Errors");
    }

    #[test]
    fn errors_debug_is_idnas_debug_text() {
        assert_eq!(errors_debug_text(), Ok("Errors".to_owned()));
        assert_eq!(
            errors_debug_text(),
            Ok(format!("{:?}", idna::Errors::default()))
        );
    }

    // SPDX-SnippetEnd
}
