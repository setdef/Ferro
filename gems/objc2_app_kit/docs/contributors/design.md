<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>

SPDX-License-Identifier: CC-BY-4.0
-->

# ferro-objc2_app_kit

ferro-objc2_app_kit binds objc2-app-kit, the crate through which Rust uses
AppKit, so that a process holds one copy of it ([ADR
008](../../../../docs/contributors/adr/008.md), #605). The programs of
ferro-arboard, ferro-global_hotkey, ferro-rfd, and ferro-tao use it, on
macOS alone. No other system's Ferro gems use it, so the gem has the shape
[`repository.md`](../../../../docs/contributors/design/repository.md), "A
crate that only some systems use", describes, and is built as ferro-objc2 is
([`gems/objc2/docs/contributors/design.md`](../../../objc2/docs/contributors/design.md)):
its two crates, how dyld finds the library, and how the extension reaches
Ruby are in that document. This one holds what is objc2-app-kit's: what the
library holds, which features it is built with, and what another gem's build
has to match to use it. Citations are to objc2-app-kit 0.3.2, rustc 1.100.1,
and Cargo 1.100.1, the versions the gem builds with.

## What the library holds

The library holds the crate's Rust methods over the methods of the classes
its features cover, about 2,400 symbols, and leaves the classes themselves
to the framework. The fixture prints a value of `NSEventModifierFlags`,
since a window or the pasteboard would reach your desktop.

objc2-app-kit is built on objc2, block2, libc, bitflags, dispatch2,
objc2-core-foundation, objc2-foundation, objc2-core-graphics, and
objc2-uniform-type-identifiers, which other gems' programs use too, and a
crate can't use two shared libraries that each contain a third (#470,
"Facts"). So `ferro_objc2_app_kit_dylib` depends on the library crates of
ferro-objc2, ferro-block2, ferro-libc, ferro-bitflags, ferro-dispatch2,
ferro-objc2_core_foundation, ferro-objc2_foundation,
ferro-objc2_core_graphics, and ferro-objc2_uniform_type_identifiers, which
`extconf.rb` copies into `ext/` from the releases `needs.yml` lists, and
`lib/ferro/objc2_app_kit.rb` requires those gems first, so that dyld answers
the requests for their libraries with the copies they loaded.

## objc2-app-kit's features

The library is built with the union of what `cargo tree -e
normal,no-proc-macro` for `aarch64-apple-darwin` lists for the four
programs, in every option set: 7 features for ferro-arboard's, 4 for
ferro-global_hotkey's, 18 for ferro-rfd's, and 29 for ferro-tao's, 39 in
all. They are `std`, `alloc`, `bitflags`, `block2`, `objc2-core-foundation`,
`objc2-core-graphics`, `objc2-uniform-type-identifiers`, `NSAlert`,
`NSApplication`, `NSBezierPath`, `NSButton`, `NSColor`, `NSControl`,
`NSCursor`, `NSDockTile`, `NSDragging`, `NSEvent`, `NSGraphics`,
`NSGraphicsContext`, `NSImage`, `NSImageView`, `NSOpenGLView`,
`NSOpenPanel`, `NSPanel`, `NSPasteboard`, `NSPasteboardItem`,
`NSPopUpButton`, `NSProgressIndicator`, `NSResponder`,
`NSRunningApplication`, `NSSavePanel`, `NSScreen`, `NSTextField`,
`NSTextInputClient`, `NSTextInputContext`, `NSUserActivity`, `NSView`,
`NSWindow`, and `NSWindowScripting`. The crate's default has 307, and turns
on the crates of six more of Apple's frameworks, which no Ferro gem's
program contains. A program that comes to ask for another feature is a new
release of this gem.

Cargo hashes a crate's features into the names of its symbols, so a gem that
uses the library builds objc2-app-kit with these, and no feature is one an
installer can choose
([`cargo-features.md`](../../../../docs/contributors/design/cargo-features.md)).
Whoever binds objc2-app-kit's items sorts the rest into those the gem builds
in and those it drops.

## A gem that uses ferro-objc2_app_kit

Another gem's extension uses this library when its build matches the
library's. `test/fixtures/dependent` stands for such an extension, and
`test/test_sharing.rb` builds it on every system, and loads it with
ferro-objc2_app_kit and without it. Such a gem does for each of
ferro-rb_sys, ferro-objc2, ferro-block2, ferro-libc, ferro-bitflags,
ferro-dispatch2, ferro-objc2_core_foundation, ferro-objc2_foundation,
ferro-objc2_core_graphics, and ferro-objc2_uniform_type_identifiers what
their design documents list, and does for objc2-app-kit what ferro-objc2's
lists for objc2
([`gems/objc2/docs/contributors/design.md`](../../../objc2/docs/contributors/design.md),
"A gem that uses ferro-objc2"): it holds `ferro_objc2_app_kit_dylib` at
`ext/ferro_objc2_app_kit_dylib` on every system, and depends on it on macOS
alone.

## What it doesn't do

- It doesn't bind any item of objc2-app-kit yet, so
  `Ferro::Objc2AppKit::Native` is empty.
- Its extension doesn't mark itself Ractor-safe, since it has no methods.
- Nothing in it lists the gems that use it, or checks at another gem's
  install that its build matches the library's.
