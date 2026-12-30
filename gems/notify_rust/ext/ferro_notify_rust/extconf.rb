# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "mkmf"
require "rb_sys/mkmf"
require "digest"
require "tmpdir"
require "yaml"

# The extension and notify-rust's shared library run on the shared library of
# std that ferro-std carries, so the gem builds with ferro-std's toolchain.
# They reach Ruby through magnus, whose shared library ferro-magnus carries, on
# the shared libraries of rb-sys and bytes that ferro-rb_sys and ferro-bytes
# carry. notify-rust's takes each crate notify-rust shares with another gem
# from the library of that crate's gem
# (gems/notify_rust/docs/contributors/design.md, "The crates it shares"). So
# they compile against the library crates of those gems and the patched magnus
# that ferro-magnus holds. Each gem needs.yml lists is the release it lists,
# beside this gem in a checkout of the repository, as Bundler makes of a git
# source, or else installed, as RubyGems installs a dependency before the gem
# that needs it. ferro-std's FerroStdNeeds finds a needed gem by that rule, so
# extconf.rb finds ferro-std by it first, to load the class
# (gems/std/docs/contributors/design.md, "Finding the gems a gem needs").
ferro_std = YAML.safe_load_file(File.join(__dir__, "needs.yml")).fetch("ferro-std")
std_dir = File.expand_path("../../../std", __dir__)
std_dir = Gem::Specification.find_by_name("ferro-std", "= #{ferro_std}").gem_dir unless File.file?(File.join(std_dir, "ferro-std.gemspec"))
require File.join(std_dir, "ext", "ferro_std", "toolchain")
require File.join(std_dir, "ext", "ferro_std", "needs")
require File.join(std_dir, "lib", "ferro", "std", "internal", "library_features")
needs = FerroStdNeeds.new("ferro-notify_rust", __dir__)
begin
  listed = YAML.safe_load_file(File.join(__dir__, "needs.yml")).keys
  needed_dirs = (listed - ["ferro-std"]).to_h { |name| [name.delete_prefix("ferro-"), needs.dir(name)] }
rescue FerroStdNeeds::Missing => e
  abort e.message
end

toolchain = FerroStdToolchain.of
begin
  toolchain.check!
rescue FerroStdToolchain::Refused => e
  abort "ferro-notify_rust builds with ferro-std #{ferro_std}'s toolchain. #{e.message}"
end

# Each needed gem carries its crate's library crate at the path this gem's
# Cargo.toml takes it from. magnus's path in this workspace is hashed into the
# names of its symbols, so the patched magnus goes where ferro-magnus holds it
# (gems/magnus/docs/contributors/design.md, "magnus's path"), and so do the
# Rust that ferro-time's library links and its patched time-macros
# (gems/time/docs/contributors/design.md, "A gem that uses ferro-time").
gem_dir = File.expand_path("../..", __dir__)
require File.join(needed_dirs.fetch("rb_sys"), "ext", "ferro_rb_sys", "library_crate")
library_crates = needed_dirs.to_h { |name, dir| [File.join(dir, "ext", "ferro_#{name}_dylib"), "ext/ferro_#{name}_dylib"] }
library_crates[File.join(needed_dirs.fetch("magnus"), "vendor", "magnus_magnus")] = "vendor/magnus_magnus"
%w[ext/ferro_time_core vendor/time_macros_time].each { |folder| library_crates[File.join(needed_dirs.fetch("time"), folder)] = folder }
library_crates.each { |source, folder| FerroRbSysLibraryCrate.new(source:, folder:).write(gem_dir) }

# time's library is built with large-dates or without, by its installer's
# choice, which Cargo hashes into the names that a library on it imports, so
# the gem builds with what the installed ferro-time records
# (gems/std/docs/contributors/design.md, "The features a library was built
# with"). Only on macOS does notify-rust's library use that one.
if RbConfig::CONFIG["host_os"].include?("darwin")
  begin
    time_features = Ferro::Std.const_get(:LibraryFeatures).installed("ferro-time", needed_dirs.fetch("time"))
  rescue Ferro::Std.const_get(:LibraryFeatures)::Missing => e
    abort e.message
  end
end

# --locked: build against the Cargo.lock shipped with the gem, the versions
# the repository tested, and fail rather than resolve newer ones.
#
# --features and --no-default-features: Cargo's own flags, which choose
# notify-rust's features at install, as in gem install ferro-notify_rust --
# --features=preview-macos-un, or Bundler's build.ferro-notify_rust setting
# (docs/contributors/design/cargo-features.md). mkmf reads them from the
# arguments RubyGems passes after --, and rb_sys hands them to Cargo, which
# refuses a feature Cargo.toml lacks. Given without =, --features reads as
# true.
#
# --enable-test-hooks: the repository's own compiles pass it
# (tasks/compile.rake), to build the hooks its tests read (the test-hooks
# feature in Cargo.toml). The hooks are off unless the installer passes
# the option (gem install -- --enable-test-hooks, a Bundler build config,
# or CONFIGURE_ARGS reach mkmf), which only the repository's own build
# does (.agents/skills/bind-crate/SKILL.md, Test hooks).
#
# rb_sys's Makefile hands every RbConfig::CONFIG entry to rb-sys's build
# script as RBCONFIG_<key> (rb_sys 0.9.130, cargo_builder.rb,
# rb_config_env), which reads one before RbConfig itself. Windows' names
# for environment variables ignore case, so keys that differ only in case,
# as CPPFLAGS and cppflags do, arrive as one variable with either value.
# There bindgen got an empty CPPFLAGS and lost RubyInstaller's
# -DSIZEOF_RB_LEN_T=8, binding Ruby 4.1's 64-bit lengths as 32 bits
# (docs/contributors/design/repository.md, "Builds"). rb_sys writes no
# Makefile line for a nil value (mkmf.rb, env_line), and an entry the
# Makefile leaves out, rb-sys reads from RbConfig.
features = arg_config("--features")
abort "--features takes a comma-separated list, as Cargo's does: --features=preview-macos-un" if features == true
features = features.to_s.split(",").map(&:strip).reject(&:empty?)
if Gem.win_platform?
  ambiguous = RbConfig::CONFIG.keys.group_by(&:downcase).values.select { |keys| keys.size > 1 }.flatten
end
# gcc-ar, which archives the C code that rb-sys's build script compiles,
# fails on a path of 260 characters or more, as MinGW's tools have no
# long-path support (Git and Rust do). The longest path it gets is 79
# characters below ./target (target/release/build/rb-sys-<hash>/out/cc/
# libcompiled-<hash>.a), so a folder as deep as Bundler's for a git source
# can fail with "unable to copy file" (setdef/Ferro #300). rb_sys's
# Makefile builds in ./target unless RB_SYS_CARGO_TARGET_DIR names
# another folder (rb_sys 0.9.130, mkmf.rb). So where ./target is more than
# 100 characters, which leaves twice that room, and the installer named
# no folder, Cargo builds in a short folder of the temporary folder named
# for the build folder, which the install removes with its other
# artifacts (rubygems_clean_dirs)
# (docs/contributors/design/repository.md, "Long paths on Windows").
short_target = nil
if Gem.win_platform? && !ENV.key?("RB_SYS_CARGO_TARGET_DIR") && File.join(Dir.pwd, "target").size > 100
  candidate = File.join(Dir.tmpdir, "ferro-#{Digest::SHA256.hexdigest(Dir.pwd)[0, 8]}")
  short_target = candidate if candidate.size <= 100 && candidate.match?(%r{\A[\w:/.~-]+\z})
end
create_rust_makefile("ferro/notify_rust/ferro_notify_rust") do |r|
  r.extra_cargo_args += ["--locked"]
  r.extra_cargo_args += ["--no-default-features"] if arg_config("--no-default-features")
  r.features += features
  r.features += ["test-hooks"] if enable_config("test-hooks", false)
  r.features += time_features.cargo_features if time_features
  # rb_sys passes these after its own, to the extension's crate alone,
  # since they follow `cargo rustc --`.
  r.extra_rustc_args += toolchain.rustc_args
  # The shared libraries' crates are crates the extension depends on, which
  # those arguments don't reach, and rustc links a dylib with std as a
  # shared library only when told to
  # (gems/rb_sys/docs/contributors/design.md, "How the libraries are
  # linked").
  r.extra_rustflags += toolchain.rustflags
  r.target = toolchain.target if toolchain.target
  ambiguous&.each { |key| r.env["RBCONFIG_#{key}"] = nil }
  if short_target
    r.env["RB_SYS_CARGO_TARGET_DIR"] = short_target
    r.rubygems_clean_dirs += [short_target]
  end
end

# The system's loader looks for notify-rust's shared library in the
# extension's folder, so make copies the library beside the extension, and make
# install puts it where it puts the extension, in a RubyGems install and in the
# repository's lib/ alike. The copy is in the build folder, which a RubyGems
# install's clean of Cargo's folders leaves alone. Cargo leaves the library
# where it leaves the extension, under the name Cargo gives a dylib, since
# the crate is a path package. The libraries of the other gems stay where
# those gems put them.
#
# A gem that uses the library builds it with the features recorded here
# (gems/std/docs/contributors/design.md, "The features a library was built
# with"), as Ferro::NotifyRust::FEATURES lists them: the ones chosen, and
# notify-rust's default, unless it is left out. On macOS the features that
# time's library was built with are recorded beside them, where
# lib/ferro/notify_rust/internal/time_library.rb reads them.
built = arg_config("--no-default-features") ? features : ["z", *features]
offered = %w[z preview-macos-un d d_vendored]
File.open("Makefile", "a") do |makefile|
  makefile.puts <<~MAKE

    # notify-rust as a shared library, beside the extension (extconf.rb).
    FERRO_NOTIFY_RUST_DYLIB_NAME = $(SOEXT_PREFIX)ferro_notify_rust_dylib.$(SOEXT)
    FERRO_NOTIFY_RUST_DYLIB = $(RUSTLIBDIR)/$(FERRO_NOTIFY_RUST_DYLIB_NAME)

    ferro-notify-rust-dylib: $(DLLIB)
    \t$(Q) $(COPY) "$(FERRO_NOTIFY_RUST_DYLIB)" .

    install-so: ferro-notify-rust-dylib

    install-ferro-notify-rust-dylib: install-so
    \t$(ECHO) installing $(FERRO_NOTIFY_RUST_DYLIB_NAME) to $(RUBYARCHDIR)
    \t$(Q) $(MAKEDIRS) $(RUBYARCHDIR)
    \t$(INSTALL_PROG) $(FERRO_NOTIFY_RUST_DYLIB_NAME) $(RUBYARCHDIR)

    all: ferro-notify-rust-dylib
    install: install-ferro-notify-rust-dylib
  MAKE
  record = Ferro::Std.const_get(:LibraryFeatures).new("ferro-notify_rust", offered & built)
  [record, time_features].compact.each do |each|
    each.write(Dir.pwd)
    makefile.puts each.makefile_rules
  end
end
