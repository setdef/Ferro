// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The native half of ferro-std.
//!
//! rustc links this extension with Rust's standard library as a shared
//! library (`-C prefer-dynamic`, which `extconf.rb` passes), so the
//! system's loader loads that library when Ruby loads the extension. Every
//! other Ferro gem whose extension rustc linked the same way then finds
//! the library already loaded, by its name, and uses this copy
//! (`gems/std/docs/contributors/design.md`).
//!
//! The extension defines `Ferro::Std::Native`, a private module, and
//! nothing in it yet: the gem binds std's items as other gems come to
//! need them. It reaches Ruby's C API through declarations of its own,
//! since rb-sys and magnus, which the other gems reach it through, are
//! crates of gems that need this one ("How the extension reaches Ruby").

use std::hint::black_box;
use std::os::raw::{c_char, c_ulonglong};

/// Ruby's `VALUE`, an unsigned integer as wide as a pointer on every system
/// Ruby builds for (Ruby 4.1.0-preview1's
/// `include/ruby/internal/value.h:102-113`).
type Value = usize;

// SAFETY: each declaration is the function's C prototype in Ruby's headers
// (Ruby 4.1.0-preview1's `include/ruby/internal/module.h:88` and `:130`,
// the same in Ruby 4.0), with `Value` for `VALUE` and `c_char` for `char`.
// Ruby's library defines both, and the extension finds them in the process
// as every extension finds Ruby's C API: rb_sys's Makefile links it with
// `-undefined dynamic_lookup` on macOS and with Ruby's DLL on Windows.
#[allow(unsafe_code)]
unsafe extern "C" {
    fn rb_define_module(name: *const c_char) -> Value;
    fn rb_define_module_under(outer: Value, name: *const c_char) -> Value;
}

/// The ABI version of the Ruby the extension was built for, which
/// `extconf.rb` reads from that Ruby's `config.h`, or 0 for a release of
/// Ruby, which defines none (Ruby 4.1.0-preview1's
/// `include/ruby/internal/abi.h:4-27`).
const RUBY_ABI_VERSION: c_ulonglong = match option_env!("FERRO_STD_RUBY_ABI_VERSION") {
    Some(version) => match c_ulonglong::from_str_radix(version, 10) {
        Ok(version) => version,
        Err(_) => panic!("FERRO_STD_RUBY_ABI_VERSION is not a number"),
    },
    None => 0,
};

/// The ABI version of the Ruby the extension was built for, as Ruby asks
/// for it.
///
/// A Ruby that isn't a release calls this before it initializes the
/// extension, and refuses the extension unless it answers that Ruby's own
/// ABI version (Ruby's `dln.c`, `dln_load_and_init`); it does so only off
/// Windows (`abi.h:29-33`). A C extension gets the function from `abi.h`,
/// and rb-sys defines it for the other gems' extensions.
#[allow(unsafe_code)]
#[unsafe(no_mangle)]
pub const extern "C" fn ruby_abi_version() -> c_ulonglong {
    RUBY_ABI_VERSION
}

/// What Ruby calls once it has loaded the extension.
#[allow(non_snake_case, unsafe_code)]
#[unsafe(no_mangle)]
pub extern "C" fn Init_ferro_std() {
    // On Linux and Windows the linker makes the extension depend on std's
    // shared library only where the extension refers to one of its
    // symbols: rustc links with --as-needed on Linux, and a Windows DLL
    // imports only what it refers to. Nothing else here calls into std, so
    // the extension refers to std::process::id, which is neither generic
    // nor marked #[inline] and so is compiled into the library alone.
    black_box(std::process::id as fn() -> u32);
    // SAFETY: Ruby calls Init_ferro_std as it loads the extension, on the
    // thread that holds the GVL, as it calls every extension's
    // initializing function, which defines modules with these calls (Ruby
    // 4.1.0-preview1's doc/extension.rdoc, "Write the C Code" and "Class
    // and Module Definition"). Each name is a NUL-terminated C string that
    // lives for the whole program. rb_define_module raises TypeError when
    // Ferro is a class; the raise leaves this frame by longjmp, and the
    // frame holds no value with a destructor for the jump to skip.
    unsafe {
        let ferro = rb_define_module(c"Ferro".as_ptr());
        let gem = rb_define_module_under(ferro, c"Std".as_ptr());
        rb_define_module_under(gem, c"Native".as_ptr());
    }
}
