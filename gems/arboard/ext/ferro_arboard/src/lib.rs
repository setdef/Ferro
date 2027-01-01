// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The native half of ferro-arboard: Ruby bindings for arboard 3.7.0.
//!
//! Ruby owns the public API (`lib/ferro/arboard`). This crate defines
//! `Ferro::Arboard::Clipboard`, its constructor, and one private method per
//! terminal operation of arboard's `Get`, `Set`, and `Clear` builders. Each
//! private method hands the settings the Ruby builder collected to the
//! library, which makes arboard's builder and completes it
//! (`gems/arboard/docs/contributors/design.md`, "Ruby above, Rust below").
//! Beside it, the private module `Ferro::Arboard::Native` formats arboard's
//! `Debug` texts, so Ruby's `debug` methods cannot drift from the crate.
//!
//! The library's three rules, for errors, panics, and memory, hold for every
//! method here.
//!
//! arboard is in `ferro_arboard_dylib`, the shared library this extension
//! links, with the clipboard and its calls, so another gem's extension has
//! them too. `ferro_arboard_core` holds what calls nothing in Ruby
//! (`gems/arboard/docs/contributors/design.md`, "The crates").

use std::borrow::Cow;
use std::panic::{self, AssertUnwindSafe};

use ferro_arboard_core::failure::{panic_message, std_answers, Failure};
use ferro_arboard_core::{settings, FEATURES};
use ferro_arboard_dylib::error::{base_error, raised};
use ferro_arboard_dylib::parts::{self, SetArgs};
use ferro_arboard_dylib::{clipboard, memory, Clipboard};
// rustc links a crate only where the code names it, so naming the library
// crates is what makes rustc take magnus and rb-sys from those shared
// libraries.
use ferro_magnus_dylib as _;
use ferro_rb_sys_dylib as _;
use magnus::rb_sys::AsRawValue;
use magnus::{
    function, method, prelude::*, typed_data::Obj, Error, RArray, RClass, RString, Ruby, Symbol,
};

/// The Ruby `Ferro::Arboard::Native::NoClone`, which a Ruby `Get`, `Set`,
/// and `Clear` hold because arboard's builders have no `Clone`. It holds
/// nothing and has no Marshal hook, so Ruby 4.1, which copies a plain object
/// for another Ractor field by field, refuses the builder that holds it, as
/// the translation table's Ractor row has it, and Marshal refuses it too
/// (`docs/contributors/design/translation.md`, "Sending to another Ractor").
#[magnus::wrap(class = "Ferro::Arboard::Native::NoClone", free_immediately, size)]
struct NoClone;

/// A new `NoClone`.
const fn no_clone() -> NoClone {
    NoClone
}

/// The `arboard::Error` variant `name`, with `description` for `Unknown`.
/// Ruby's error classes send only their own names.
fn arboard_error(
    ruby: &Ruby,
    name: Symbol,
    description: Option<RString>,
) -> Result<arboard::Error, Error> {
    let description = description
        .map(|text| memory::owned_text(ruby, text))
        .transpose()?;
    match name.name()?.as_ref() {
        "ContentNotAvailable" => Ok(arboard::Error::ContentNotAvailable),
        "ClipboardNotSupported" => Ok(arboard::Error::ClipboardNotSupported),
        "ClipboardOccupied" => Ok(arboard::Error::ClipboardOccupied),
        "ConversionFailure" => Ok(arboard::Error::ConversionFailure),
        "Unknown" => Ok(arboard::Error::Unknown {
            description: description.unwrap_or_default(),
        }),
        other => Err(Error::new(
            ruby.exception_arg_error(),
            format!("unknown arboard::Error variant {other}"),
        )),
    }
}

/// `Error#debug` for the variant `name`: arboard's hand-written `Debug`
/// (`src/common.rs:69-90`), formatted by Rust.
fn error_debug(ruby: &Ruby, name: Symbol, description: Option<RString>) -> Result<RString, Error> {
    memory::debug_str(ruby, &arboard_error(ruby, name, description)?)
}

/// What std's `Error` answers for the variant `name`: `description`, then
/// `source` and `cause`, which are `nil` where arboard's impl keeps the
/// trait's defaults, as its empty `impl Error for Error {}` does
/// (`src/common.rs:67`). A `name` of `nil` stands for no variant, and the
/// impl is the same for every one. An answer that is an error is raised
/// as `ArgumentError`, since the gem has no Ruby value for one.
fn error_std(
    ruby: &Ruby,
    name: Option<Symbol>,
    description: Option<RString>,
) -> Result<RArray, Error> {
    let error = match name {
        None => arboard::Error::ContentNotAvailable,
        Some(name) => arboard_error(ruby, name, description)?,
    };
    let (description, source, cause) =
        panic::catch_unwind(AssertUnwindSafe(|| std_answers(&error)))
            .map_err(|payload| raised(ruby, &Failure::Panic(panic_message(payload.as_ref()))))?;
    if let Some(held) = source.or(cause) {
        return Err(Error::new(
            base_error(ruby)?,
            format!("arboard's Error answered an error the gem has no Ruby value for: {held}"),
        ));
    }
    let description = memory::utf8_str(ruby, &description)?;
    memory::array(
        ruby,
        &[
            description.as_value(),
            ruby.qnil().as_value(),
            ruby.qnil().as_value(),
        ],
    )
}

/// `ImageData#debug`: the `Debug` arboard derives for `ImageData`
/// (`src/common.rs:126`), formatted by Rust over the same fields, as Ruby
/// grows the text (`memory::debug_str`).
fn image_data_debug(
    ruby: &Ruby,
    width: usize,
    height: usize,
    bytes: RString,
) -> Result<RString, Error> {
    let raw = bytes.as_raw();
    // SAFETY: magnus asks that Ruby neither free nor change `bytes` while
    // the slice lives (`RString::as_slice`, magnus 0.10.0
    // `src/r_string.rs:562-590`). While Rust formats, Ruby only appends to
    // the text, which doesn't run Ruby code, and a GC an append starts neither
    // frees nor moves `bytes`, whose VALUE `raw` keeps on this frame's stack
    // until the guard below (`memory::binary_copy` cites Ruby's source).
    #[allow(unsafe_code)]
    let pixels = unsafe { bytes.as_slice() };
    let text = memory::debug_str(
        ruby,
        &arboard::ImageData {
            width,
            height,
            bytes: Cow::Borrowed(pixels),
        },
    );
    rb_sys::rb_gc_guard!(raw);
    text
}

/// `ImageData`'s bytes: a new binary String with the bytes of `bytes`, for
/// Ruby to freeze. Ruby's own copies of a whole String (`String.new` with
/// an encoding on Ruby's master since 14285dee21, `String#b`,
/// `String#byteslice`, `String#replace`, and `dup` of a String subclass)
/// reach `str_replace_shared_without_enc`, which adds `len + termlen` in
/// `rb_len_t` to compare it with the embedded capacity
/// (`string.c:1537-1548` at fa7fcd4952, `:1470-1481` at v4.0.10). Where
/// `rb_len_t` is a 32-bit `long`, as on
/// Windows built with MinGW, the sum overflows for a String of `2**31 - 1`
/// bytes, and Ruby copies it into an embedded slot and crashes.
/// `rb_str_new` sizes its buffer with `rb_xmalloc_mul_add_mul` in `size_t`
/// (`str_enc_new`, `string.c:1099-1143` at fa7fcd4952, `:1071-1115` at
/// v4.0.10), so it copies any length.
fn binary_copy(ruby: &Ruby, bytes: RString) -> Result<RString, Error> {
    memory::binary_copy(ruby, bytes)
}

/// `LinuxClipboardKind#debug`: the `Debug` arboard derives for it
/// (`src/platform/linux/mod.rs:104`), formatted by Rust.
#[cfg(all(
    unix,
    not(any(target_os = "macos", target_os = "android", target_os = "emscripten"))
))]
fn linux_clipboard_kind_debug(ruby: &Ruby, name: Symbol) -> Result<RString, Error> {
    memory::debug_str(ruby, &parts::kind(ruby, name)?)
}

/// `LinuxClipboardKind#to_i`: the variant's integer value, the number
/// Rust's `as u8` gives for the fieldless enum
/// (`src/platform/linux/mod.rs:104-122`).
#[cfg(all(
    unix,
    not(any(target_os = "macos", target_os = "android", target_os = "emscripten"))
))]
fn linux_clipboard_kind_to_i(ruby: &Ruby, name: Symbol) -> Result<u8, Error> {
    parts::kind(ruby, name).map(|selection| selection as u8)
}

/// `SetExtLinux#wait_until`'s check: raises `RangeError` where the
/// deadline is given, as Rust panics where it builds the `Instant`.
#[cfg(all(
    unix,
    not(any(target_os = "macos", target_os = "android", target_os = "emscripten"))
))]
fn check_deadline(ruby: &Ruby, remaining: f64) -> Result<(), Error> {
    parts::instant(ruby, remaining).map(drop)
}

/// `Clipboard.new`: the clipboard is an instance of the receiver, as
/// `Class#new` makes one (`Ruby::obj_wrap_as`), so a subclass gets an instance
/// of itself.
fn open(ruby: &Ruby, class: RClass) -> Result<Obj<Clipboard>, Error> {
    Ok(ruby.obj_wrap_as(Clipboard::new(ruby)?, class))
}

/// `Get#text`.
fn get_text(
    ruby: &Ruby,
    clipboard: &Clipboard,
    selection: Option<Symbol>,
) -> Result<RString, Error> {
    let text = clipboard.get_text(ruby, parts::get_settings(ruby, selection)?)?;
    memory::utf8_str(ruby, &text)
}

/// `Get#html`.
fn get_html(
    ruby: &Ruby,
    clipboard: &Clipboard,
    selection: Option<Symbol>,
) -> Result<RString, Error> {
    let html = clipboard.get_html(ruby, parts::get_settings(ruby, selection)?)?;
    memory::utf8_str(ruby, &html)
}

/// `Get#image`, as `[width, height, bytes]` for Ruby to wrap in `ImageData`.
fn get_image(
    ruby: &Ruby,
    clipboard: &Clipboard,
    selection: Option<Symbol>,
) -> Result<(usize, usize, RString), Error> {
    let image = clipboard.get_image(ruby, parts::get_settings(ruby, selection)?)?;
    let bytes = memory::binary_str(ruby, &image.bytes)?;
    Ok((image.width, image.height, bytes))
}

/// `Get#file_list`.
fn get_file_list(
    ruby: &Ruby,
    clipboard: &Clipboard,
    selection: Option<Symbol>,
) -> Result<RArray, Error> {
    let paths = clipboard.get_file_list(ruby, parts::get_settings(ruby, selection)?)?;
    parts::paths_to_ruby(ruby, &paths)
}

/// `Clear#default`, or `ClearExtLinux#clipboard` with a selection.
fn clear(ruby: &Ruby, clipboard: &Clipboard, selection: Option<Symbol>) -> Result<(), Error> {
    clipboard.clear(ruby, parts::clear_settings(ruby, selection)?)
}

/// `Set#text`.
fn set_text(ruby: &Ruby, clipboard: &Clipboard, text: RString, args: SetArgs) -> Result<(), Error> {
    let settings = parts::set_settings(ruby, args)?;
    clipboard.set_text(ruby, settings, memory::owned_text(ruby, text)?)
}

/// `Set#html`.
fn set_html(
    ruby: &Ruby,
    clipboard: &Clipboard,
    html: RString,
    alt_text: Option<RString>,
    args: SetArgs,
) -> Result<(), Error> {
    let settings = parts::set_settings(ruby, args)?;
    let html = memory::owned_text(ruby, html)?;
    let alt_text = alt_text
        .map(|text| memory::owned_text(ruby, text))
        .transpose()?;
    clipboard.set_html(ruby, settings, html, alt_text)
}

/// `Set#image`, which refuses a shape before it copies the bytes.
fn set_image(
    ruby: &Ruby,
    clipboard: &Clipboard,
    width: usize,
    height: usize,
    bytes: RString,
    args: SetArgs,
) -> Result<(), Error> {
    let settings = parts::set_settings(ruby, args)?;
    clipboard::refuse_shape(ruby, bytes.len(), width, height)?;
    let bytes = Cow::Owned(memory::owned_bytes(ruby, bytes)?);
    clipboard.set_image(
        ruby,
        settings,
        arboard::ImageData {
            width,
            height,
            bytes,
        },
    )
}

/// `Set#file_list`.
fn set_file_list(
    ruby: &Ruby,
    clipboard: &Clipboard,
    paths: RArray,
    args: SetArgs,
) -> Result<(), Error> {
    let settings = parts::set_settings(ruby, args)?;
    clipboard.set_file_list(ruby, settings, parts::paths(ruby, paths)?)
}

/// How many calls have run with the GVL released, whichever gem made them, for
/// the tests that check which calls release it. A hook: only a build with
/// the `test-hooks` feature has it (`Cargo.toml`).
#[cfg(feature = "test-hooks")]
fn native_gvl_releases(_clipboard: &Clipboard) -> usize {
    ferro_arboard_core::gvl::releases()
}

/// The test hooks, private methods of `Clipboard` that only a build with
/// the `test-hooks` feature has (`Cargo.toml`), so a gem built without the
/// option has none, and `rbs:parity` needs no signature for them.
/// `Native::TEST_HOOKS` marks such a build, so the packaging check refuses
/// any package that has it.
#[cfg(feature = "test-hooks")]
fn define_test_hooks(class: magnus::RClass, native: magnus::RModule) -> Result<(), Error> {
    native.const_set("TEST_HOOKS", true)?;
    class.define_private_method("native_gvl_releases", method!(native_gvl_releases, 0))?;
    Ok(())
}

/// Whether this extension was built with each feature of `FEATURES`, in its
/// order.
const BUILT: [bool; FEATURES.len()] = [cfg!(feature = "wayland-data-control")];

/// `Native.features`: the features of the gem's `[features]` table this
/// extension was built with, in the table's order, which Ruby freezes as
/// `Ferro::Arboard::FEATURES`
/// (`docs/contributors/design/cargo-features.md`, "What the design
/// accepts").
fn features(ruby: &Ruby) -> Result<RArray, Error> {
    let built: Vec<&str> = FEATURES
        .iter()
        .zip(BUILT)
        .filter_map(|(name, built)| built.then_some(*name))
        .collect();
    memory::utf8_array(ruby, &built)
}

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    // SAFETY: Ruby asks a Ractor-safe extension to share no unshareable
    // object between Ractors and to be thread-safe, along with the libraries
    // it calls (doc/extension.rdoc:2207-2286 at Ruby v4.0.1). This crate
    // and the library keep no Ruby value in a static except magnus's class
    // lookups, and classes are shareable (extension.rdoc:2239-2240). The
    // library's one wrapped type is a `Lock` around arboard's clipboard, built of std's `Mutex`
    // and `Condvar`, and arboard asserts its `Clipboard` is `Send + Sync`
    // (arboard src/lib.rs:510-516). On Linux the clipboard drops on a thread
    // of its own, which counts the drop under another `Mutex`. extension.rdoc:2278-2280 says a
    // frozen-shareable object's wrapped data must not be mutated. The
    // library reads that rule as a guard against unsynchronized mutation and
    // deliberately mutates a frozen clipboard under its lock, which
    // `Send + Sync` makes sound; that is a reading of the rule, not what it
    // literally says. `NoClone` holds nothing. The unblocking function the library's `gvl.rs` gives Ruby may run
    // on another Ractor's thread, and touches only that lock. Every other
    // value a method touches is an argument or the receiver, which Ruby
    // guarantees are the calling Ractor's own or shareable
    // (extension.rdoc:2260-2261). `rb_ext_ractor_safe` takes a plain flag,
    // called from `Init_` as extension.rdoc:2218-2220 asks.
    #[allow(unsafe_code)]
    unsafe {
        rb_sys::rb_ext_ractor_safe(true);
    }

    #[cfg(all(
        unix,
        not(any(target_os = "macos", target_os = "android", target_os = "emscripten"))
    ))]
    ferro_arboard_dylib::finish_drops_at_exit(ruby);

    let arboard = ruby.define_module("Ferro")?.define_module("Arboard")?;
    arboard.const_set("PLATFORM", ruby.to_symbol(settings::NAME))?;

    let class = arboard.define_class("Clipboard", ruby.class_object())?;
    class.undef_default_alloc_func();
    // Resolve magnus's lazy class lookup now, on the main Ractor, for each
    // wrapped type. It is a OnceLock: two Ractors wrapping their first
    // object at once would race to fill it, and the loser would block in
    // the lock, holding its Ractor's GVL, while the winner looks the class
    // up, which allocates and may wait at a GC barrier for that same
    // Ractor. Filled here, it never blocks again. `NoClone` is resolved
    // below, once its class exists.
    let _ = <Clipboard as magnus::TypedData>::class(ruby);
    class.define_singleton_method("new", method!(open, 0))?;
    class.define_private_method("native_get_text", method!(get_text, 1))?;
    class.define_private_method("native_get_html", method!(get_html, 1))?;
    class.define_private_method("native_get_image", method!(get_image, 1))?;
    class.define_private_method("native_get_file_list", method!(get_file_list, 1))?;
    class.define_private_method("native_clear", method!(clear, 1))?;
    class.define_private_method("native_set_text", method!(set_text, 2))?;
    class.define_private_method("native_set_html", method!(set_html, 3))?;
    class.define_private_method("native_set_image", method!(set_image, 4))?;
    class.define_private_method("native_set_file_list", method!(set_file_list, 2))?;

    let native = arboard.define_module("Native")?;
    // Ruby allocates none of these: `no_clone` makes the one object.
    native
        .define_class("NoClone", ruby.class_object())?
        .undef_default_alloc_func();
    let _ = <NoClone as magnus::TypedData>::class(ruby);
    native.define_singleton_method("no_clone", function!(no_clone, 0))?;
    #[cfg(feature = "test-hooks")]
    define_test_hooks(class, native)?;
    native.define_singleton_method("features", function!(features, 0))?;
    native.define_singleton_method("error_debug", function!(error_debug, 2))?;
    native.define_singleton_method("error_std", function!(error_std, 2))?;
    native.define_singleton_method("image_data_debug", function!(image_data_debug, 3))?;
    native.define_singleton_method("binary_copy", function!(binary_copy, 1))?;
    #[cfg(all(
        unix,
        not(any(target_os = "macos", target_os = "android", target_os = "emscripten"))
    ))]
    native.define_singleton_method(
        "linux_clipboard_kind_debug",
        function!(linux_clipboard_kind_debug, 1),
    )?;
    #[cfg(all(
        unix,
        not(any(target_os = "macos", target_os = "android", target_os = "emscripten"))
    ))]
    native.define_singleton_method(
        "linux_clipboard_kind_to_i",
        function!(linux_clipboard_kind_to_i, 1),
    )?;
    #[cfg(all(
        unix,
        not(any(target_os = "macos", target_os = "android", target_os = "emscripten"))
    ))]
    native.define_singleton_method("linux_check_deadline", function!(check_deadline, 1))?;
    Ok(())
}
