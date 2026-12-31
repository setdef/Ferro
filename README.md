# Ferro

[![CI](https://badgen.net/github/checks/setdef/Ferro/trunk/CI?label=CI)](https://github.com/setdef/Ferro/actions/workflows/ci.yml?query=branch%3Atrunk)
[![Platforms](https://img.shields.io/badge/platforms-macOS%20%7C%20Windows%20%7C%20Linux-a2c93e)](#the-gems)
[![Forum: Discussion](https://img.shields.io/badge/forum-discussion-5865F2.svg?logo=discourse)](https://forum.setdef.com/tags/c/ferro/discussion)
[![Forum: Bug Reports](https://img.shields.io/badge/forum-bug_reports-4954d5.svg?logo=discourse)](https://forum.setdef.com/tags/c/ferro/bug)
[![Forum: Announcements](https://img.shields.io/badge/forum-announcements-3b44ac.svg?logo=discourse)](https://forum.setdef.com/tags/c/ferro/announcement)
[![Certified Shovelware](https://justin.searls.co/img/shovelware.svg)](https://justin.searls.co/shovelware/)

Rust crates for Ruby, one gem per crate.

For some jobs, Rust has a crate and Ruby has nothing to match it:
reading the system clipboard, catching a keyboard shortcut while another
program has focus, opening the system's file dialog, or reading a URL,
a domain name, or a date the way a browser or a Rust program reads it.
Each Ferro gem is for one Rust crate. What a gem binds, which is what you
can call from Ruby, keeps the crate's names, errors, error messages, and
behavior, so the crate's documentation describes it too. Where it differs
from the crate, the gem's documentation says how, and why. A gem binds
all, some, or none of its crate: [The gems](#the-gems) lists the level of
each.

Ferro is for Ruby developers who need what one of those crates does, in
a command-line tool, a desktop app, or code that trades data with a Rust
program. [Tokra](https://github.com/setdef/Tokra), a port of
[Tauri](https://tauri.app/) to Ruby, builds on Ferro's gems.

Compared with what you may use now:

- **Ruby's standard library** has no clipboard, global shortcuts, native
  dialogs, or desktop notifications. Where it overlaps with a crate, it
  follows other rules: `URI` raises `URI::InvalidURIError` on
  `HTTPS://Bücher.example\shop`, a URL a browser opens, and `Time.parse`
  reads `2026-02-30` as March 2, a date the time crate refuses.
- **Writing a binding yourself**, with
  [magnus](https://github.com/matsadler/magnus) and
  [rb-sys](https://github.com/oxidize-rb/rb-sys) as Ferro does, you bind
  the methods your project calls, under names you choose, and keep up
  with each release of the crate yourself. Ferro's aim for each gem is
  the crate's whole public API at its latest release. A gem stays at 0.x
  until it binds that. Each gem's README says which release of the crate
  the gem has. A Ferro gem catches a panic in the crate and raises an
  exception you can rescue, where magnus alone turns the panic into Ruby's
  `fatal`, which ends the process. Each gem ships RBS signatures and RDoc
  for its whole API.

## The gems

Install a gem by its name, such as `gem install ferro-url`, or add it to an
app with `bundle add ferro-url`. Each gem has a folder under `gems/`, and its
README there says what it runs on, what an install needs, and how to use it.
[ferro.setdef.com/docs](https://ferro.setdef.com/docs/) lists a docs site for
each gem, with its reference online.

A gem's level is how much of its crate it binds:

- **Full:** every public item of the crate's latest release is bound, has
  another form in Ruby, or is documented as impossible to bind, and an audit
  against the crate's source found nothing left.
- **Partial:** the gem binds some of the crate, or binds a release that isn't
  the latest, or hasn't passed that audit yet. Its [1.0.0
  issue](https://github.com/setdef/Ferro/issues?q=is%3Aissue+in%3Atitle+%221.0.0%22)
  lists what's left.
- **None:** the gem binds none of the crate yet, and carries it for the other
  gems.
- **Never:** the crate has nothing that Ruby could call, such as a crate that
  is one macro for Rust code, so the gem only ever carries it.

When two gems use one crate, a third gem carries the crate as a shared
library for both, so that a Ruby process holds it once. RubyGems installs
that gem with the ones that require it, so you don't install a gem at None or
Never yourself.

Each table has the gems in order of level, from Full to Never, and by name
within a level.

### Gems for Linux, macOS, and Windows

| Gem | Level | Crate |
| - | - | - |
| [ferro-arboard](gems/arboard/README.rdoc) | Full | [arboard](https://docs.rs/arboard), which reads and writes the system clipboard's text, HTML, images, and lists of files. |
| [ferro-dirs](gems/dirs/README.rdoc) | Full | [dirs](https://docs.rs/dirs), which finds where the user's configuration, cache, data, and other files belong on Linux, macOS, and Windows. |
| [ferro-global_hotkey](gems/global_hotkey/README.rdoc) | Full | [global-hotkey](https://docs.rs/global-hotkey), which registers a keyboard shortcut for the whole system, and sends an event each time someone presses or releases it. |
| [ferro-idna](gems/idna/README.rdoc) | Full | [idna](https://docs.rs/idna), which turns a Unicode domain name into the ASCII form DNS looks up, and back, by the rules browsers follow. |
| [ferro-kdl](gems/kdl/README.rdoc) | Full | [kdl](https://docs.rs/kdl), which reads a KDL document, keeps its comments and spacing when it prints it, and gives the position of each fault in a bad one. |
| [ferro-notify_rust](gems/notify_rust/README.rdoc) | Full | [notify-rust](https://docs.rs/notify-rust), which shows a desktop notification, with buttons, and waits for the one the person clicks. |
| [ferro-percent_encoding](gems/percent_encoding/README.rdoc) | Full | [percent-encoding](https://docs.rs/percent-encoding), which percent encodes text and bytes with a set of characters you build for where they go, and decodes them. |
| [ferro-rfd](gems/rfd/README.rdoc) | Full | [rfd](https://docs.rs/rfd), which opens the system's dialogs to pick files or a folder, choose where to save, or ask a question with a few buttons. |
| [ferro-time](gems/time/README.rdoc) | Full | [time](https://docs.rs/time), which parses, formats, and computes dates, times of day, UTC offsets, and durations. |
| [ferro-url](gems/url/README.rdoc) | Full | [url](https://docs.rs/url), which parses, resolves, changes, and serializes URLs by the [WHATWG URL Standard](https://url.spec.whatwg.org/), as browsers do. |
| [ferro-urlpattern](gems/urlpattern/README.rdoc) | Full | [urlpattern](https://docs.rs/urlpattern), which matches URLs against patterns such as `/users/:id` by the [URLPattern standard](https://wicg.github.io/urlpattern/). |
| [ferro-dpi](gems/dpi/README.rdoc) | Partial | [dpi](https://docs.rs/dpi), Rust's positions, sizes, and distances on screen in physical or logical pixels, and the conversions between them at a screen's scale factor. |
| [ferro-form_urlencoded](gems/form_urlencoded/README.rdoc) | Partial | [form_urlencoded](https://docs.rs/form_urlencoded), which reads and writes the `application/x-www-form-urlencoded` text of HTML forms and URL query strings. |
| [ferro-raw_window_handle](gems/raw_window_handle/README.rdoc) | Partial | [raw-window-handle](https://docs.rs/raw-window-handle), Rust's types for each kind of window that windowing and graphics crates pass each other, such as a Windows `HWND`, so that one crate's window can be another's parent. |
| [ferro-tao](gems/tao/README.rdoc) | Partial | [tao](https://docs.rs/tao), which opens windows and runs the event loop that waits for their input, on Linux, macOS, and Windows. |
| [ferro-usage_lib](gems/usage_lib/README.rdoc) | Partial | [usage-lib](https://docs.rs/usage-lib), which parses a program's command line by a [usage](https://usage.jdx.dev) spec, shows its help, and writes its man page and shell completions. |
| [ferro-bitflags](gems/bitflags/README.rdoc) | None | [bitflags](https://docs.rs/bitflags), which generates types whose values are sets of named bits. |
| [ferro-bytes](gems/bytes/README.rdoc) | None | [bytes](https://docs.rs/bytes), Rust's types for working with bytes. |
| [ferro-crossbeam_channel](gems/crossbeam_channel/README.rdoc) | None | [crossbeam-channel](https://docs.rs/crossbeam-channel), Rust's channels between threads. |
| [ferro-crossbeam_utils](gems/crossbeam_utils/README.rdoc) | None | [crossbeam-utils](https://docs.rs/crossbeam-utils), Rust's tools for concurrent code. |
| [ferro-either](gems/either/README.rdoc) | None | [either](https://docs.rs/either), whose `Either` type holds a value of one of two types. |
| [ferro-icu_collections](gems/icu_collections/README.rdoc) | None | [icu_collections](https://docs.rs/icu_collections), ICU4X's sets of Unicode code points, and tries that map code points and sequences of 16-bit units to values. |
| [ferro-icu_locale_core](gems/icu_locale_core/README.rdoc) | None | [icu_locale_core](https://docs.rs/icu_locale_core), which parses and writes Unicode language and locale identifiers. |
| [ferro-icu_properties](gems/icu_properties/README.rdoc) | None | [icu_properties](https://docs.rs/icu_properties), ICU4X's Unicode character properties. |
| [ferro-icu_properties_data](gems/icu_properties_data/README.rdoc) | None | [icu_properties_data](https://docs.rs/icu_properties_data), ICU4X's data of Unicode character properties. |
| [ferro-icu_provider](gems/icu_provider/README.rdoc) | None | [icu_provider](https://docs.rs/icu_provider), through which ICU4X's libraries load Unicode and locale data. |
| [ferro-image](gems/image/README.rdoc) | None | [image](https://docs.rs/image), Rust's crate that reads, writes, and changes images. |
| [ferro-libc](gems/libc/README.rdoc) | None | [libc](https://docs.rs/libc), Rust's declarations of each system's C library. |
| [ferro-litemap](gems/litemap/README.rdoc) | None | [litemap](https://docs.rs/litemap), a key-value map kept in one sorted vector. |
| [ferro-log](gems/log/README.rdoc) | None | [log](https://docs.rs/log), Rust's logging facade. |
| [ferro-magnus](gems/magnus/README.rdoc) | None | [magnus](https://docs.rs/magnus), the crate every Ferro gem's Rust calls Ruby through. |
| [ferro-memchr](gems/memchr/README.rdoc) | None | [memchr](https://docs.rs/memchr), which searches bytes for a byte or a substring. |
| [ferro-miette](gems/miette/README.rdoc) | None | [miette](https://docs.rs/miette), Rust's diagnostic errors. |
| [ferro-num_traits](gems/num_traits/README.rdoc) | None | [num-traits](https://docs.rs/num-traits), Rust's traits for numbers. |
| [ferro-once_cell](gems/once_cell/README.rdoc) | None | [once_cell](https://docs.rs/once_cell), Rust's cells that are written once. |
| [ferro-potential_utf](gems/potential_utf/README.rdoc) | None | [potential_utf](https://docs.rs/potential_utf), string and character types whose contents aren't checked to be valid Unicode. |
| [ferro-proc_macro2](gems/proc_macro2/README.rdoc) | None | [proc-macro2](https://docs.rs/proc-macro2), which reads and writes Rust tokens outside a procedural macro. |
| [ferro-rb_sys](gems/rb_sys/README.rdoc) | None | [rb-sys](https://docs.rs/rb-sys), Rust's bindings to Ruby's C API. |
| [ferro-regex](gems/regex/README.rdoc) | None | [regex](https://docs.rs/regex), Rust's regular expressions. |
| [ferro-serde](gems/serde/README.rdoc) | None | [serde](https://docs.rs/serde), Rust's framework for serializing and deserializing data. |
| [ferro-serde_core](gems/serde_core/README.rdoc) | None | [serde_core](https://docs.rs/serde_core), the traits of Rust's serde. |
| [ferro-smallvec](gems/smallvec/README.rdoc) | None | [smallvec](https://docs.rs/smallvec), Rust's vector that holds a few items in place. |
| [ferro-std](gems/std/README.rdoc) | None | [std](https://doc.rust-lang.org/std/), Rust's standard library. |
| [ferro-tinystr](gems/tinystr/README.rdoc) | None | [tinystr](https://docs.rs/tinystr), ASCII strings whose length has a fixed upper bound. |
| [ferro-unicode_ident](gems/unicode_ident/README.rdoc) | None | [unicode-ident](https://docs.rs/unicode-ident), which says whether a character can start or continue a Unicode identifier. |
| [ferro-unicode_width](gems/unicode_width/README.rdoc) | None | [unicode-width](https://docs.rs/unicode-width/0.1.14), which says how many terminal columns text takes. |
| [ferro-utf8_iter](gems/utf8_iter/README.rdoc) | None | [utf8_iter](https://docs.rs/utf8_iter), which iterates over the characters of bytes that may be invalid UTF-8. |
| [ferro-winnow](gems/winnow/README.rdoc) | None | [winnow](https://docs.rs/winnow), Rust's parser combinators. |
| [ferro-writeable](gems/writeable/README.rdoc) | None | [writeable](https://docs.rs/writeable), whose `Writeable` trait writes a value as text. |
| [ferro-yoke](gems/yoke/README.rdoc) | None | [yoke](https://docs.rs/yoke), which keeps data that borrows from a buffer together with that buffer. |
| [ferro-zerofrom](gems/zerofrom/README.rdoc) | None | [zerofrom](https://docs.rs/zerofrom), Rust's trait for making a value that borrows from another instead of copying it. |
| [ferro-zerotrie](gems/zerotrie/README.rdoc) | None | [zerotrie](https://docs.rs/zerotrie), whose tries map byte strings to numbers. |
| [ferro-zerovec](gems/zerovec/README.rdoc) | None | [zerovec](https://docs.rs/zerovec), vectors and maps that read their items from a byte buffer without copying them. |
| [ferro-cfg_if](gems/cfg_if/README.rdoc) | Never | [cfg-if](https://docs.rs/cfg-if), Rust's macro for choosing code by the target and features. |
| [ferro-stable_deref_trait](gems/stable_deref_trait/README.rdoc) | Never | [stable_deref_trait](https://docs.rs/stable_deref_trait), Rust's marker traits for types whose dereferenced address stays put when they move. |
| [ferro-thiserror](gems/thiserror/README.rdoc) | Never | [thiserror](https://docs.rs/thiserror), Rust's derive macro for errors. |

### Gems for macOS

| Gem | Level | Crate |
| - | - | - |
| [ferro-block2](gems/block2/README.rdoc) | None | [block2](https://docs.rs/block2), Rust's closures as Apple's C blocks. |
| [ferro-core_foundation_sys](gems/core_foundation_sys/README.rdoc) | None | [core-foundation-sys](https://docs.rs/core-foundation-sys), Rust's declarations of Apple's Core Foundation. |
| [ferro-dispatch2](gems/dispatch2/README.rdoc) | None | [dispatch2](https://docs.rs/dispatch2), Rust's interface to Apple's Grand Central Dispatch. |
| [ferro-objc2](gems/objc2/README.rdoc) | None | [objc2](https://docs.rs/objc2), Rust's interface to the Objective-C runtime. |
| [ferro-objc2_app_kit](gems/objc2_app_kit/README.rdoc) | None | [objc2-app-kit](https://docs.rs/objc2-app-kit), Rust's interface to Apple's AppKit. |
| [ferro-objc2_core_foundation](gems/objc2_core_foundation/README.rdoc) | None | [objc2-core-foundation](https://docs.rs/objc2-core-foundation), Rust's interface to Apple's Core Foundation. |
| [ferro-objc2_core_graphics](gems/objc2_core_graphics/README.rdoc) | None | [objc2-core-graphics](https://docs.rs/objc2-core-graphics), Rust's interface to Apple's Core Graphics. |
| [ferro-objc2_foundation](gems/objc2_foundation/README.rdoc) | None | [objc2-foundation](https://docs.rs/objc2-foundation), Rust's interface to Apple's Foundation. |
| [ferro-objc2_uniform_type_identifiers](gems/objc2_uniform_type_identifiers/README.rdoc) | None | [objc2-uniform-type-identifiers](https://docs.rs/objc2-uniform-type-identifiers), Rust's interface to Apple's file types. |

### Gems for Windows

| Gem | Level | Crate |
| - | - | - |
| [ferro-windows](gems/windows/README.rdoc) | None | [windows](https://docs.rs/windows/0.62.2), Rust's calls to Windows' API, COM, and the Windows Runtime. |
| [ferro-windows_core](gems/windows_core/README.rdoc) | None | [windows-core](https://docs.rs/windows-core/0.62.2), Rust's types for COM and the Windows Runtime. |
| [ferro-windows_sys](gems/windows_sys/README.rdoc) | None | [windows-sys](https://docs.rs/windows-sys/0.61.2), Rust's declarations of Windows' API. |
| [ferro-windows_version](gems/windows_version/README.rdoc) | None | [windows-version](https://docs.rs/windows-version/0.1.7), which reads the version of Windows that is running. |
| [ferro-windows_link](gems/windows_link/README.rdoc) | Never | [windows-link](https://docs.rs/windows-link/0.2.1), Rust's `link!` macro. |

### Gems for Linux, some for another system too

| Gem | Level | Crate |
| - | - | - |
| [ferro-futures_core](gems/futures_core/README.rdoc) | None | [futures-core](https://docs.rs/futures-core), the core traits of Rust's futures, for Linux and macOS. |
| [ferro-futures_io](gems/futures_io/README.rdoc) | None | [futures-io](https://docs.rs/futures-io), Rust's traits for asynchronous input and output, for Linux and macOS. |
| [ferro-parking](gems/parking/README.rdoc) | None | [parking](https://docs.rs/parking), which blocks a thread until another wakes it, for Linux and macOS. |
| [ferro-parking_lot](gems/parking_lot/README.rdoc) | None | [parking_lot](https://docs.rs/parking_lot/0.12.5), Rust's mutexes, reader-writer locks, and condition variables, for Linux and Windows. |
| [ferro-rustix](gems/rustix/README.rdoc) | None | [rustix](https://docs.rs/rustix), Rust's safe bindings to Unix and Linux system calls, for Linux. |
| [ferro-x11rb](gems/x11rb/README.rdoc) | None | [x11rb](https://docs.rs/x11rb/0.13.2), Rust's bindings to the X11 protocol, for Linux. |
| [ferro-pin_project_lite](gems/pin_project_lite/README.rdoc) | Never | [pin-project-lite](https://docs.rs/pin-project-lite), Rust's `pin_project!` macro, for Linux and macOS. |

The [releases page](https://github.com/setdef/Ferro/releases) lists the
gems' releases, with their notes.

## Reporting problems

Report a bug under
[Bug Reports](https://forum.setdef.com/tags/c/ferro/bug) on the setdef
forum, and ask a question under
[Discussion](https://forum.setdef.com/tags/c/ferro/discussion). Name the
gem and its version, and give your operating system, the output of
`ruby -v` and `rustc -V`, the code you ran, what you expected, and its
full output. Where a gem and its crate in Rust disagree, the bug is the
gem's.

Report a security problem privately, as [SECURITY.md](SECURITY.md) says,
never on the forum.

## Contributing

[CONTRIBUTING.md](CONTRIBUTING.md) holds the rules for everyone who
changes Ferro. To build the gems, install git and [mise](https://mise.jdx.dev),
then run `bin/setup` (`bin\setup.cmd` on Windows) in your checkout.
The "Committing to the trunk" section of CONTRIBUTING.md gives the commands
that run the tests and the checks a push has to pass.

## License

Each gem is under the license of the crate it binds, as its README says.

Everything else in this repository is licensed by what it is. The
tooling that builds, checks, and releases the gems, such as the Rakefile
and `tasks/`, is under the [MIT license](LICENSES/MIT.txt). No gem
contains any of it. The documentation outside the gems, and each
gem's README, CHANGELOG, and design document, are under
[CC BY 4.0](LICENSES/CC-BY-4.0.txt). Code examples in documentation are
under [MIT-0](LICENSES/MIT-0.txt), so you can paste them with no notice,
and `Gemfile.lock` is under [CC0 1.0](LICENSES/CC0-1.0.txt). A few files
taken from other projects, such as the RuboCop configuration in
`vendor/goodcop`, keep their [MIT](LICENSES/MIT.txt) license. The
header of each file, or [REUSE.toml](REUSE.toml), lists the file's
license, as the [REUSE Specification](https://reuse.software/spec-3.3/)
requires.

## How Ferro is made

I use four words for how code and prose comes to exist. Code or prose I
wrote, I typed by hand, with nothing generated. Code or prose I wrought,
an AI agent generated while I iterated with it, and I reviewed every
change before committing it, so I own every diff. Code or prose I
requested, an agent built with little or no review from me, but I take
ownership of the outcome or product because I tested and iterated. Code
or prose I rushed, an agent built with little or no feedback from me,
and may or may not be useful (or safe).

Everything in Ferro outside the gems' folders is rushed: AI agents built
its tooling, CI, and shared documents, this README included, with little
or no feedback from the maintainer, under the rules in
[AGENTS.md](AGENTS.md) and [CONTRIBUTING.md](CONTRIBUTING.md). In place
of review, the pre-push hook runs RuboCop and REUSE's check on each
push, and CI runs them again on Linux, macOS, and
Windows. Each gem's README says how that gem is made.
[declare-ai.org](https://declare-ai.org/1.0.0/total.html).
