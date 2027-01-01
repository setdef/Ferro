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
//! `fatal` (magnus 0.10.0 `src/error.rs:259-263`): every call into idna
//! runs under `catch_unwind` and raises `Ferro::Idna::Error` instead, and
//! the inputs idna is known to panic on are refused first, but for the
//! panic a sink's failed write can cause, which raises what the write
//! raised (`docs/contributors/design/translation.md`, the error rule).

mod callback;
mod deprecated;
mod uts46;

use ferro_idna_core::{
    capture, defaulted, errors_debug_text, panic_exception, std_answers, Panic, PANIC_CLASS,
};
use ferro_idna_dylib::idna;
use ferro_magnus_dylib::magnus::{
    self, function, prelude::*, Error, ExceptionClass, RArray, RModule, Ruby, Value,
};

/// The `Error` that `panic` raises, as "idna panicked: <message>".
pub(crate) fn panic_error(ruby: &Ruby, panic: &Panic) -> Error {
    let (path, message) = panic_exception(panic);
    raise(ruby, path, message)
}

/// The class at `path` under `Ferro::Idna`, such as `Errors` or
/// `Uts46::ProcessingError::ValidityError`.
///
/// The walk calls `const_get` on plain values. magnus's `RModule` refuses
/// a class (magnus 0.10.0 `src/module.rs:124-125`, `:221-231`), so a walk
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

/// `Errors#debug`: `errors_debug_text`, raising `Error` for a panic.
fn errors_debug(ruby: &Ruby) -> Result<String, Error> {
    errors_debug_text().map_err(|panic| panic_error(ruby, &panic))
}

/// What std's `Error` answers for `Errors`: `description`, then `source`
/// and `cause`, which are `nil` where idna's impls keep the trait's
/// defaults, as its empty `impl Error for Errors {}` do (`src/lib.rs:75`,
/// `:78`). An answer that is an error raises the gem's base `Error`, since
/// the gem has no Ruby value for one.
fn errors_std(ruby: &Ruby) -> Result<RArray, Error> {
    let (description, source, cause) = defaulted::<idna::Errors>()
        .and_then(|errors| capture(|| std_answers(&errors)))
        .map_err(|panic| panic_error(ruby, &panic))?;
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

/// Runs `operation` under `catch_unwind`, raising `Error` for a panic.
pub(crate) fn guarded<T>(
    ruby: &Ruby,
    operation: impl FnOnce() -> Result<T, Error>,
) -> Result<T, Error> {
    capture(operation).unwrap_or_else(|panic| Err(panic_error(ruby, &panic)))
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
        ferro_rb_sys_dylib::rb_sys::rb_ext_ractor_safe(true);
    }

    ferro_idna_core::install_quiet_hook();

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
    let _ = <ferro_idna_dylib::DenyList as magnus::TypedData>::class(ruby);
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
