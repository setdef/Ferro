# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "mkmf"
require "rb_sys/mkmf"
require "digest"
require "tmpdir"
require "yaml"

# The extension runs on the shared library of std that ferro-std carries, so
# it builds with ferro-std's toolchain. It reaches Ruby through magnus, and
# its program uses each crate needs.yml's gems carry as that gem's shared
# library, so it compiles against the library crates of those gems, with
# raw-window-handle's core crate and the patched magnus that ferro-magnus
# holds (gems/rfd/docs/contributors/design.md, "The crates it shares").
# Cargo reads the manifest of every path dependency whatever the target, so
# the crates that only some systems compile are copied on every system
# (docs/contributors/design/repository.md, "A crate that only some systems
# use"). Each gem needs.yml lists is the release it lists, beside this gem
# in a checkout of the repository, as Bundler makes of a git source, or else
# installed, as RubyGems installs a dependency before the gem that needs
# it. ferro-std's FerroStdNeeds finds a needed gem by that rule, so
# extconf.rb finds ferro-std by it first, to load the class
# (gems/std/docs/contributors/design.md, "Finding the gems a gem needs").
ferro_std = YAML.safe_load_file(File.join(__dir__, "needs.yml")).fetch("ferro-std")
std_dir = File.expand_path("../../../std", __dir__)
std_dir = Gem::Specification.find_by_name("ferro-std", "= #{ferro_std}").gem_dir unless File.file?(File.join(std_dir, "ferro-std.gemspec"))
require File.join(std_dir, "ext", "ferro_std", "toolchain")
require File.join(std_dir, "ext", "ferro_std", "needs")
needs = FerroStdNeeds.new("ferro-rfd", __dir__)
begin
  needed = YAML.safe_load_file(File.join(__dir__, "needs.yml")).keys - ["ferro-std"]
  dirs = needed.to_h { |name| [name, needs.dir(name)] }
rescue FerroStdNeeds::Missing => e
  abort e.message
end

toolchain = FerroStdToolchain.of
begin
  toolchain.check!
rescue FerroStdToolchain::Refused => e
  abort "ferro-rfd builds with ferro-std #{ferro_std}'s toolchain. #{e.message}"
end

# magnus's path in this workspace is hashed into the names of its symbols,
# so the patched magnus goes where ferro-magnus holds it
# (gems/magnus/docs/contributors/design.md, "magnus's path"). Each other
# gem's library crate is at ext/ferro_<name>_dylib, the path it has there,
# and so is the core crate that raw-window-handle's library links.
gem_dir = File.expand_path("../..", __dir__)
require File.join(dirs.fetch("ferro-rb_sys"), "ext", "ferro_rb_sys", "library_crate")
FerroRbSysLibraryCrate.new.write(gem_dir)
folders = dirs.except("ferro-rb_sys").map { |name, dir| [dir, "ext/#{name.tr('-', '_')}_dylib"] }
folders << [dirs.fetch("ferro-raw_window_handle"), "ext/ferro_raw_window_handle_core"]
folders << [dirs.fetch("ferro-magnus"), "vendor/magnus_magnus"]
folders.each { |dir, folder| FerroRbSysLibraryCrate.new(source: File.join(dir, folder), folder:).write(gem_dir) }

# --locked: build against the Cargo.lock shipped with the gem, the versions
# the repository tested, and fail rather than resolve newer ones.
#
# --features and --no-default-features: Cargo's own flags, which choose
# rfd's backend at install, as in gem install ferro-rfd --
# --no-default-features --features=gtk3, or Bundler's build.ferro-rfd
# setting (docs/contributors/design/cargo-features.md). mkmf reads them from
# the arguments RubyGems passes after --, and rb_sys hands them to Cargo,
# which refuses a feature Cargo.toml lacks, as rfd's build.rs refuses
# anything but one backend. Given without =, --features reads as true.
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
abort "--features takes a comma-separated list, as Cargo's does: --features=gtk3" if features == true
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
create_rust_makefile("ferro/rfd/ferro_rfd") do |r|
  r.extra_cargo_args += ["--locked"]
  # rb_sys passes these after its own, to the extension's crate alone,
  # since they follow `cargo rustc --`.
  r.extra_rustc_args += toolchain.rustc_args
  # The shared libraries' crates are crates the extension depends on, which
  # those arguments don't reach, and rustc links a dylib with std as a
  # shared library only when told to
  # (gems/rb_sys/docs/contributors/design.md, "How the libraries are
  # linked").
  r.extra_rustflags += %w[-C prefer-dynamic]
  r.target = toolchain.target if toolchain.target
  r.extra_cargo_args += ["--no-default-features"] if arg_config("--no-default-features")
  r.features += features.split(",").map(&:strip).reject(&:empty?) if features
  ambiguous&.each { |key| r.env["RBCONFIG_#{key}"] = nil }
  if short_target
    r.env["RB_SYS_CARGO_TARGET_DIR"] = short_target
    r.rubygems_clean_dirs += [short_target]
  end
end
