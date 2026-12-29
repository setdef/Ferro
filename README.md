# Ferro

[![CI](https://badgen.net/github/checks/setdef/Ferro/trunk/CI?label=CI)](https://github.com/setdef/Ferro/actions/workflows/ci.yml?query=branch%3Atrunk)
[![Platforms](https://img.shields.io/badge/platforms-macOS%20%7C%20Windows%20%7C%20Linux-a2c93e)](#the-gems)
[![Forum: Discussion](https://img.shields.io/badge/forum-discussion-5865F2.svg?logo=discourse)](https://forum.setdef.com/tags/c/ferro/discussion)
[![Forum: Bug Reports](https://img.shields.io/badge/forum-bug_reports-4954d5.svg?logo=discourse)](https://forum.setdef.com/tags/c/ferro/bug)
[![Forum: Announcements](https://img.shields.io/badge/forum-announcements-3b44ac.svg?logo=discourse)](https://forum.setdef.com/tags/c/ferro/announcement)
[![Certified Shovelware](https://justin.searls.co/img/shovelware.svg)](https://justin.searls.co/shovelware/)

Rust crates for Ruby, one gem per crate, each bound one to one.

For some jobs, Rust has a crate and Ruby has nothing to match it:
reading the system clipboard, catching a keyboard shortcut while another
program has focus, opening the system's file dialog, or reading a URL,
a domain name, or a date the way a browser or a Rust program reads it.
Ferro turns each such crate into a Ruby gem that keeps the crate's
names, errors, error messages, and behavior, so the crate's
documentation describes the gem too. Where a gem differs from its
crate, the gem's documentation says how, and why.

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
  until it binds that, and some gems bind none of it yet. Each gem's
  README says which release of the crate the gem has. A Ferro gem
  catches a panic in the crate and raises an exception you can rescue,
  where magnus alone turns the panic into Ruby's `fatal`, which ends the
  process. Each gem ships RBS signatures and RDoc for its whole API.

## The gems

Each gem has a folder under `gems/`, and its README there says how to
install the gem, what it runs on, and how to use it.

- [ferro-arboard](gems/arboard/README.rdoc) binds
  [arboard](https://docs.rs/arboard): read and write the system
  clipboard's text, HTML, images, and lists of files.
- [ferro-bytes](gems/bytes/README.rdoc) binds
  [bytes](https://docs.rs/bytes), Rust's types for working with bytes: it
  carries bytes as one shared library, which every Ferro gem a Ruby
  process loads can use. It doesn't bind any of the crate's items to
  Ruby yet.
- [ferro-dirs](gems/dirs/README.rdoc) binds [dirs](https://docs.rs/dirs):
  find where the user's configuration, cache, data, and other files
  belong on Linux, macOS, and Windows.
- [ferro-global_hotkey](gems/global_hotkey/README.rdoc) binds
  [global-hotkey](https://docs.rs/global-hotkey): register a keyboard
  shortcut for the whole system, and get an event each time someone
  presses or releases it.
- [ferro-icu_properties_data](gems/icu_properties_data/README.rdoc) binds
  [icu_properties_data](https://docs.rs/icu_properties_data), ICU4X's data
  of Unicode character properties: it carries icu_properties_data as a
  shared library, which Ferro gems build against. You can't look up a
  character's property from Ruby with it yet.
- [ferro-idna](gems/idna/README.rdoc) binds
  [idna](https://docs.rs/idna): turn a Unicode domain name into the
  ASCII form DNS looks up, and back, by the rules browsers follow.
- [ferro-kdl](gems/kdl/README.rdoc) binds [kdl](https://docs.rs/kdl):
  read a KDL document, keep its comments and spacing when you print it,
  and get the position of each fault in a bad one.
- [ferro-magnus](gems/magnus/README.rdoc) binds
  [magnus](https://docs.rs/magnus), the crate every Ferro gem's Rust
  calls Ruby through: it carries magnus as one shared library, which
  every Ferro gem a Ruby process loads can use. It doesn't bind any of
  the crate's items to Ruby yet.
- [ferro-notify_rust](gems/notify_rust/README.rdoc) binds
  [notify-rust](https://docs.rs/notify-rust): show a desktop
  notification, with buttons, and wait for the one the person clicks.
- [ferro-percent_encoding](gems/percent_encoding/README.rdoc) binds
  [percent-encoding](https://docs.rs/percent-encoding), which percent
  encodes and decodes text and bytes: percent encode text with a set of
  characters you build for where it goes, and decode it. It carries
  percent-encoding as one shared library, which Ferro gems can use.
- [ferro-rb_sys](gems/rb_sys/README.rdoc) binds
  [rb-sys](https://docs.rs/rb-sys), Rust's bindings to Ruby's C API: it
  carries rb-sys as one shared library, which every Ferro gem a Ruby
  process loads can use. It doesn't bind any of the crate's items to
  Ruby yet.
- [ferro-dpi](gems/dpi/README.rdoc) binds [dpi](https://docs.rs/dpi):
  positions, sizes, and distances on screen in physical or logical pixels,
  and the conversions between them at a screen's scale factor.
- [ferro-raw_window_handle](gems/raw_window_handle/README.rdoc) binds
  [raw-window-handle](https://docs.rs/raw-window-handle): a class for each
  kind of window that Rust's windowing and graphics crates pass each other,
  such as a Windows `HWND`, so that one gem's window can be another's parent.
- [ferro-rfd](gems/rfd/README.rdoc) binds [rfd](https://docs.rs/rfd):
  open the system's dialogs to pick files or a folder, choose where to
  save, or ask a question with a few buttons.
- [ferro-stable_deref_trait](gems/stable_deref_trait/README.rdoc) binds
  [stable_deref_trait](https://docs.rs/stable_deref_trait), Rust's marker
  traits for types whose dereferenced address stays put when they move: it
  carries stable_deref_trait as one shared library, which Ferro gems can
  build against. It binds none of the crate's items to Ruby yet.
- [ferro-std](gems/std/README.rdoc) binds Rust's standard library,
  [std](https://doc.rust-lang.org/std/): it carries std as one shared
  library, which every Ferro gem a Ruby process loads can use. It
  doesn't bind any of the crate's items to Ruby yet.
- [ferro-tao](gems/tao/README.rdoc) binds [tao](https://docs.rs/tao):
  run the event loop on Linux, macOS, and Windows, and get the raw input
  tao reports from devices. You can't open a window with it yet.
- [ferro-time](gems/time/README.rdoc) binds
  [time](https://docs.rs/time): parse, format, and compute dates, times
  of day, UTC offsets, and durations by the time crate's rules.
- [ferro-tinystr](gems/tinystr/README.rdoc) binds
  [tinystr](https://docs.rs/tinystr), ASCII strings whose length has a fixed
  upper bound: it carries tinystr as a shared library, which Ferro gems
  build against. You can't make or read one from Ruby with it yet.
- [ferro-potential_utf](gems/potential_utf/README.rdoc) binds
  [potential_utf](https://docs.rs/potential_utf), string and character types
  whose contents aren't checked to be valid Unicode: it carries potential_utf
  as a shared library, which Ferro gems build against. You can't make or read
  one from Ruby with it yet.
- [ferro-icu_locale_core](gems/icu_locale_core/README.rdoc) binds
  [icu_locale_core](https://docs.rs/icu_locale_core), which parses and
  writes Unicode language and locale identifiers: it carries icu_locale_core
  as a shared library, which Ferro gems build against. You can't parse a
  locale from Ruby with it yet.
- [ferro-icu_provider](gems/icu_provider/README.rdoc) binds
  [icu_provider](https://docs.rs/icu_provider), through which ICU4X's
  libraries load Unicode and locale data: it carries icu_provider as a shared
  library, which Ferro gems build against. You can't load data with it from
  Ruby yet.
- [ferro-icu_properties](gems/icu_properties/README.rdoc) binds
  [icu_properties](https://docs.rs/icu_properties), ICU4X's Unicode
  character properties: it carries icu_properties as a shared library, which
  Ferro gems build against. You can't
  look up a property with it from Ruby yet.
- [ferro-regex](gems/regex/README.rdoc) binds
  [regex](https://docs.rs/regex), Rust's regular expressions: it carries
  regex as a shared library, which Ferro gems can build against. You can't
  build or run a regex from Ruby with it yet.
- [ferro-form_urlencoded](gems/form_urlencoded/README.rdoc) binds
  [form_urlencoded](https://docs.rs/form_urlencoded): read and write the
  `application/x-www-form-urlencoded` text of HTML forms and URL query
  strings. It carries form_urlencoded as one shared library, which Ferro
  gems can use.
- [ferro-url](gems/url/README.rdoc) binds [url](https://docs.rs/url):
  parse, resolve, change, and serialize URLs by the
  [WHATWG URL Standard](https://url.spec.whatwg.org/), as browsers do.
- [ferro-urlpattern](gems/urlpattern/README.rdoc) binds
  [urlpattern](https://docs.rs/urlpattern): match URLs against patterns
  such as `/users/:id` by the
  [URLPattern standard](https://wicg.github.io/urlpattern/).
- [ferro-usage_lib](gems/usage_lib/README.rdoc) binds
  [usage-lib](https://docs.rs/usage-lib): parse a program's command line
  by a [usage](https://usage.jdx.dev) spec, show its help, and write its
  man page and shell completions.
- [ferro-utf8_iter](gems/utf8_iter/README.rdoc) binds
  [utf8_iter](https://docs.rs/utf8_iter), which iterates over the
  characters of bytes that may be invalid UTF-8: it carries utf8_iter as
  one shared library, which Ferro gems can use. You can't decode anything
  from Ruby with it yet.
- [ferro-objc2](gems/objc2/README.rdoc) binds
  [objc2](https://docs.rs/objc2), Rust's interface to the Objective-C
  runtime, which Ferro gems use on macOS: it carries objc2 as a shared
  library, which Ferro gems can use, and on Linux and Windows it installs
  with nothing to compile. You can't send a message to an Objective-C object
  from Ruby with it yet.
- [ferro-block2](gems/block2/README.rdoc) binds
  [block2](https://docs.rs/block2), Rust's closures as Apple's C blocks,
  which Ferro gems use on macOS: it carries block2 as a shared library,
  which Ferro gems can use, and on Linux and Windows it installs with
  nothing to compile. You can't make or call a block from Ruby with it
  yet.
- [ferro-dispatch2](gems/dispatch2/README.rdoc) binds
  [dispatch2](https://docs.rs/dispatch2), Rust's interface to Apple's
  Grand Central Dispatch, which Ferro gems use on macOS: it carries
  dispatch2 as a shared library, which Ferro gems can use, and on Linux
  and Windows it installs with nothing to compile. You can't put work on a
  queue from Ruby with it yet.
- [ferro-objc2_core_foundation](gems/objc2_core_foundation/README.rdoc) binds
  [objc2-core-foundation](https://docs.rs/objc2-core-foundation), Rust's
  interface to Apple's Core Foundation, which Ferro gems use on macOS: it
  carries objc2-core-foundation as a shared library, which Ferro gems can
  use, and on Linux and Windows it installs with nothing to compile. You
  can't make a Core Foundation object from Ruby with it yet.
- [ferro-objc2_foundation](gems/objc2_foundation/README.rdoc) binds
  [objc2-foundation](https://docs.rs/objc2-foundation), Rust's interface
  to Apple's Foundation, which Ferro gems use on macOS: it carries
  objc2-foundation as a shared library, which Ferro gems can use, and on
  Linux and Windows it installs with nothing to compile. You can't make a
  Foundation object from Ruby with it yet.
- [ferro-objc2_core_graphics](gems/objc2_core_graphics/README.rdoc) binds
  [objc2-core-graphics](https://docs.rs/objc2-core-graphics), Rust's
  interface to Apple's Core Graphics, which Ferro gems use on macOS: it
  carries objc2-core-graphics as a shared library, which Ferro gems can
  use, and on Linux and Windows it installs with nothing to compile. You
  can't make a Core Graphics image from Ruby with it yet.
- [ferro-objc2_uniform_type_identifiers](gems/objc2_uniform_type_identifiers/README.rdoc) binds
  [objc2-uniform-type-identifiers](https://docs.rs/objc2-uniform-type-identifiers),
  Rust's interface to Apple's file types, which Ferro gems use on macOS:
  it carries objc2-uniform-type-identifiers as a shared library, which
  Ferro gems can use, and on Linux and Windows it installs with nothing to
  compile. You can't ask for a file's type from Ruby with it yet.
- [ferro-objc2_app_kit](gems/objc2_app_kit/README.rdoc) binds
  [objc2-app-kit](https://docs.rs/objc2-app-kit), Rust's interface to
  Apple's AppKit, which Ferro gems use on macOS: it carries objc2-app-kit
  as a shared library, which Ferro gems can use, and on Linux and Windows
  it installs with nothing to compile. You can't open a window from Ruby
  with it yet.
- [ferro-core_foundation_sys](gems/core_foundation_sys/README.rdoc) binds
  [core-foundation-sys](https://docs.rs/core-foundation-sys), Rust's
  declarations of Apple's Core Foundation, which Ferro gems use on macOS:
  it carries core-foundation-sys as a shared library, which Ferro gems can
  use, and on Linux and Windows it installs with nothing to compile. You
  can't call Core Foundation from Ruby with it yet.
- [ferro-libc](gems/libc/README.rdoc) binds
  [libc](https://docs.rs/libc), Rust's declarations of each system's C
  library: it carries libc as a shared library, which Ferro gems build
  against. You can't call a C function from Ruby with it yet.
- [ferro-smallvec](gems/smallvec/README.rdoc) binds
  [smallvec](https://docs.rs/smallvec), Rust's vector that holds a few
  items in place: it carries smallvec as a shared library, which Ferro
  gems can use. You can't make a `SmallVec` from Ruby with it yet.
- [ferro-memchr](gems/memchr/README.rdoc) binds
  [memchr](https://docs.rs/memchr), which searches bytes for a byte or a
  substring: it carries memchr as a shared library, which Ferro gems build
  against. You can't search anything from Ruby with it yet.
- [ferro-either](gems/either/README.rdoc) binds
  [either](https://docs.rs/either), whose `Either` type holds a value of one
  of two types: it carries either as a shared library, which Ferro gems can
  build against. You can't make an `Either` from Ruby with it yet.
- [ferro-bitflags](gems/bitflags/README.rdoc) binds
  [bitflags](https://docs.rs/bitflags), which generates types whose values are
  sets of named bits: it carries bitflags as a shared library, which Ferro
  gems can use. You can't make a flags type from Ruby with it yet.
- [ferro-cfg_if](gems/cfg_if/README.rdoc) binds
  [cfg-if](https://docs.rs/cfg-if), Rust's macro for choosing code by the
  target and features: it carries cfg-if as a shared library, which Ferro
  gems build against. Its one item is a macro, so there is nothing to call
  from Ruby.
- [ferro-num_traits](gems/num_traits/README.rdoc) binds
  [num-traits](https://docs.rs/num-traits), Rust's traits for numbers: it
  carries num-traits as a shared library, which Ferro gems can use. You can't
  compute anything from Ruby with it yet.
- [ferro-log](gems/log/README.rdoc) binds
  [log](https://docs.rs/log), Rust's logging facade: it carries log as a shared
  library, so Ferro gems that run on it log to one logger. You can't set a
  logger from Ruby with it yet.
- [ferro-once_cell](gems/once_cell/README.rdoc) binds
  [once_cell](https://docs.rs/once_cell), Rust's cells that are written once:
  it carries once_cell as a shared library, which Ferro gems build against.
  You can't make a cell from Ruby with it yet.
- [ferro-crossbeam_utils](gems/crossbeam_utils/README.rdoc) binds
  [crossbeam-utils](https://docs.rs/crossbeam-utils), Rust's tools for
  concurrent code: it carries crossbeam-utils as a shared library, which
  Ferro gems build against. You can't call any of it from Ruby yet.
- [ferro-serde_core](gems/serde_core/README.rdoc) binds
  [serde_core](https://docs.rs/serde_core), the traits of Rust's serde: it
  carries serde_core as a shared library, which Ferro gems can use. You can't
  serialize anything from Ruby with it yet.
- [ferro-crossbeam_channel](gems/crossbeam_channel/README.rdoc) binds
  [crossbeam-channel](https://docs.rs/crossbeam-channel), Rust's channels
  between threads: it carries crossbeam-channel as a shared library, which
  Ferro gems build against. You can't make a channel from Ruby with it yet.
- [ferro-image](gems/image/README.rdoc) binds
  [image](https://docs.rs/image), Rust's crate that reads, writes, and changes
  images: it carries image as a shared library, which Ferro gems can build
  against. You can't open an image from Ruby with it yet.
- [ferro-thiserror](gems/thiserror/README.rdoc) binds
  [thiserror](https://docs.rs/thiserror), Rust's derive macro for errors: it
  carries thiserror 2 as a shared library, which Ferro gems build against. Its
  one item is a macro, so there is nothing to call from Ruby.
- [ferro-serde](gems/serde/README.rdoc) binds
  [serde](https://docs.rs/serde), Rust's framework for serializing and
  deserializing data: it carries serde as a shared library, which Ferro gems
  can use. You can't serialize anything from Ruby with it yet.
- [ferro-winnow](gems/winnow/README.rdoc) binds
  [winnow](https://docs.rs/winnow), Rust's parser combinators: it carries
  winnow as a shared library, which Ferro gems can use. You can't parse
  anything from Ruby with it yet.
- [ferro-unicode_width](gems/unicode_width/README.rdoc) binds
  [unicode-width](https://docs.rs/unicode-width/0.1.14), which says how many
  terminal columns text takes, at 0.1.14, not its latest release, which the
  crates that share it can't use: it carries unicode-width as a shared
  library, which Ferro gems can use. You can't measure text from Ruby with it
  yet.
- [ferro-rustix](gems/rustix/README.rdoc) binds
  [rustix](https://docs.rs/rustix), Rust's safe bindings to Unix and Linux
  system calls, which Ferro gems use on Linux: it carries rustix as a shared
  library, which Ferro gems build against. You can't call it from Ruby yet.
- [ferro-miette](gems/miette/README.rdoc) binds
  [miette](https://docs.rs/miette), Rust's diagnostic errors: it carries
  miette as a shared library, which Ferro gems can use. You can't print a
  diagnostic from Ruby with it yet.
- [ferro-pin_project_lite](gems/pin_project_lite/README.rdoc) binds
  [pin-project-lite](https://docs.rs/pin-project-lite), Rust's `pin_project!`
  macro, which Ferro gems use on Linux and macOS: it carries it as a shared
  library, which Ferro gems build against. Its one item is a macro, so there
  is nothing to call from Ruby.
- [ferro-futures_core](gems/futures_core/README.rdoc) binds
  [futures-core](https://docs.rs/futures-core), the core traits of Rust's
  futures, which Ferro gems use on Linux and macOS: it carries futures-core as
  a shared library, which Ferro gems build against. You can't use it from
  Ruby yet.
- [ferro-windows_link](gems/windows_link/README.rdoc) binds
  [windows-link](https://docs.rs/windows-link/0.2.1), Rust's `link!` macro, which
  Ferro gems use on Windows: it carries it as a shared library, which Ferro gems
  build against. Its one item is a macro, so there is nothing to call from Ruby.
- [ferro-windows_core](gems/windows_core/README.rdoc) binds
  [windows-core](https://docs.rs/windows-core/0.62.2), Rust's types for COM and
  the Windows Runtime, which Ferro gems use on Windows: it carries it as a
  shared library, which Ferro gems build against. You can't use it from Ruby
  yet.
- [ferro-futures_io](gems/futures_io/README.rdoc) binds
  [futures-io](https://docs.rs/futures-io), Rust's traits for asynchronous
  input and output, which Ferro gems use on Linux and macOS: it carries
  futures-io as a shared library, which Ferro gems build against. You can't
  use it from Ruby yet.
- [ferro-windows_version](gems/windows_version/README.rdoc) binds
  [windows-version](https://docs.rs/windows-version/0.1.7), which reads the
  version of Windows that is running, and which Ferro gems use on Windows: it
  carries it as a shared library, which Ferro gems build against. You can't
  use it from Ruby yet.
- [ferro-windows_sys](gems/windows_sys/README.rdoc) binds
  [windows-sys](https://docs.rs/windows-sys/0.61.2), Rust's declarations of
  Windows' API, which Ferro gems use on Windows: it carries it as a shared
  library, which Ferro gems build against. You can't use it from Ruby yet.
- [ferro-parking](gems/parking/README.rdoc) binds
  [parking](https://docs.rs/parking), which blocks a thread until another
  wakes it, which Ferro gems use on Linux and macOS: it carries parking as a
  shared library, which Ferro gems build against. You can't use it from Ruby
  yet.
- [ferro-windows](gems/windows/README.rdoc) binds
  [windows](https://docs.rs/windows/0.62.2), Rust's calls to Windows' API, COM,
  and the Windows Runtime, which Ferro gems use on Windows: it carries it as a
  shared library, which Ferro gems build against. You can't use it from Ruby
  yet.
- [ferro-x11rb](gems/x11rb/README.rdoc) binds
  [x11rb](https://docs.rs/x11rb/0.13.2), Rust's bindings to the X11
  protocol, which Ferro gems use on Linux: it carries x11rb 0.13.2, which
  isn't the latest release, as a shared library, which Ferro gems build
  against. You can't use it from Ruby yet.
- [ferro-parking_lot](gems/parking_lot/README.rdoc) binds
  [parking_lot](https://docs.rs/parking_lot/0.12.5), Rust's mutexes,
  reader-writer locks, and condition variables, which Ferro gems use on Linux
  and Windows: it carries parking_lot 0.12.5, which isn't the latest release,
  as a shared library, which Ferro gems build against. You can't use it from
  Ruby yet.
- [ferro-unicode_ident](gems/unicode_ident/README.rdoc) binds
  [unicode-ident](https://docs.rs/unicode-ident), which says whether a
  character can start or continue a Unicode identifier: it carries
  unicode-ident as a shared library, which Ferro gems can use. You can't test
  a character from Ruby with it yet.
- [ferro-proc_macro2](gems/proc_macro2/README.rdoc) binds
  [proc-macro2](https://docs.rs/proc-macro2), which reads and writes Rust
  tokens outside a procedural macro: it carries proc-macro2 as a shared
  library, which Ferro gems can use. You can't read a token from Ruby with it
  yet.
- [ferro-writeable](gems/writeable/README.rdoc) binds
  [writeable](https://docs.rs/writeable), whose `Writeable` trait writes a
  value as text: it carries writeable as one shared library, which Ferro
  gems can use. It writes nothing from Ruby yet.
- [ferro-zerofrom](gems/zerofrom/README.rdoc) binds
  [zerofrom](https://docs.rs/zerofrom), Rust's trait for making a value
  that borrows from another instead of copying it: it carries zerofrom as
  one shared library, which Ferro gems build against. It converts nothing
  from Ruby yet.
- [ferro-litemap](gems/litemap/README.rdoc) binds
  [litemap](https://docs.rs/litemap), a key-value map kept in one sorted
  vector: it carries litemap as a shared library, which Ferro gems build
  against. You can't make or read a map from Ruby with it yet.
- [ferro-yoke](gems/yoke/README.rdoc) binds
  [yoke](https://docs.rs/yoke), which keeps data that borrows from a buffer
  together with that buffer: it carries yoke as a shared library, which
  Ferro gems build against. You can't make or read a yoke from Ruby with it
  yet.
- [ferro-zerovec](gems/zerovec/README.rdoc) binds
  [zerovec](https://docs.rs/zerovec), vectors and maps that read their items
  from a byte buffer without copying them: it carries zerovec as a shared
  library, which Ferro gems build against. You can't make or read one from
  Ruby with it yet.
- [ferro-zerotrie](gems/zerotrie/README.rdoc) binds
  [zerotrie](https://docs.rs/zerotrie), whose tries map byte strings to
  numbers: it carries zerotrie as a shared library, which Ferro gems build
  against. You can't make or read a trie from Ruby with it yet.
- [ferro-icu_collections](gems/icu_collections/README.rdoc) binds
  [icu_collections](https://docs.rs/icu_collections), ICU4X's sets of
  Unicode code points, and tries that map code points and sequences of
  16-bit units to values: it carries icu_collections as a shared library,
  which Ferro gems build against. You can't make or read a set or trie from
  Ruby with it yet.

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
of review, the pre-push hook runs the tooling's tests, RuboCop, and
REUSE's check on each push, and CI runs them again on Linux, macOS, and
Windows. Each gem's README says how that gem is made.
[declare-ai.org](https://declare-ai.org/1.0.0/total.html).
