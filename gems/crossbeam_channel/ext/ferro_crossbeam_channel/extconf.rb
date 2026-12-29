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

# The extension and crossbeam-channel's shared library run on the shared
# library of std that ferro-std carries, so they build with ferro-std's
# toolchain. The extension reaches Ruby through magnus, whose shared library
# ferro-magnus carries, on the shared libraries of rb-sys and bytes that
# ferro-rb_sys and ferro-bytes carry, and crossbeam-channel's library takes
# crossbeam-utils from the shared library that ferro-crossbeam_utils carries.
# So they compile against the library crates of those four gems and the
# patched magnus that ferro-magnus holds
# (gems/crossbeam_channel/docs/contributors/design.md).
# Each of the five gems is the release needs.yml lists, beside this gem in
# a checkout of the repository, as Bundler makes of a git source, or else
# installed, as RubyGems installs a dependency before the gem that needs
# it. ferro-std's FerroStdNeeds finds a needed gem by that rule, so
# extconf.rb finds ferro-std by it first, to load the class
# (gems/std/docs/contributors/design.md, "Finding the gems a gem needs").
ferro_std = YAML.safe_load_file(File.join(__dir__, "needs.yml")).fetch("ferro-std")
std_dir = File.expand_path("../../../std", __dir__)
std_dir = Gem::Specification.find_by_name("ferro-std", "= #{ferro_std}").gem_dir unless File.file?(File.join(std_dir, "ferro-std.gemspec"))
require File.join(std_dir, "ext", "ferro_std", "toolchain")
require File.join(std_dir, "ext", "ferro_std", "needs")
needs = FerroStdNeeds.new("ferro-crossbeam_channel", __dir__)
begin
  rb_sys_dir = needs.dir("ferro-rb_sys")
  bytes_dir = needs.dir("ferro-bytes")
  magnus_dir = needs.dir("ferro-magnus")
  crossbeam_utils_dir = needs.dir("ferro-crossbeam_utils")
rescue FerroStdNeeds::Missing => e
  abort e.message
end

toolchain = FerroStdToolchain.of
begin
  toolchain.check!
rescue FerroStdToolchain::Refused => e
  abort "ferro-crossbeam_channel builds with ferro-std #{ferro_std}'s toolchain. #{e.message}"
end

# magnus's path in this workspace is hashed into the names of its symbols,
# so the patched magnus goes where ferro-magnus holds it
# (gems/magnus/docs/contributors/design.md, "magnus's path").
gem_dir = File.expand_path("../..", __dir__)
require File.join(rb_sys_dir, "ext", "ferro_rb_sys", "library_crate")
FerroRbSysLibraryCrate.new.write(gem_dir)
{
  File.join(bytes_dir, "ext", "ferro_bytes_dylib") => "ext/ferro_bytes_dylib",
  File.join(magnus_dir, "ext", "ferro_magnus_dylib") => "ext/ferro_magnus_dylib",
  File.join(crossbeam_utils_dir, "ext", "ferro_crossbeam_utils_dylib") => "ext/ferro_crossbeam_utils_dylib",
  File.join(magnus_dir, "vendor", "magnus_magnus") => "vendor/magnus_magnus",
}.each { |source, folder| FerroRbSysLibraryCrate.new(source:, folder:).write(gem_dir) }

# --locked: build against the Cargo.lock shipped with the gem, the versions
# the repository tested, and fail rather than resolve newer ones.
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
if Gem.win_platform?
  ambiguous = RbConfig::CONFIG.keys.group_by(&:downcase).values.select { |keys| keys.size > 1 }.flatten
end
# gcc-ar, which archives the C code that rb-sys's build script compiles,
# fails on a path of 260 characters or more, as MinGW's tools have no
# long-path support. So where ./target is more than 100 characters and
# the installer named no folder, Cargo builds in a short folder of the
# temporary folder named for the build folder, which the install removes
# with its other artifacts (docs/contributors/design/repository.md, "Long
# paths on Windows"; ferro-dirs's extconf.rb says more).
short_target = nil
if Gem.win_platform? && !ENV.key?("RB_SYS_CARGO_TARGET_DIR") && File.join(Dir.pwd, "target").size > 100
  candidate = File.join(Dir.tmpdir, "ferro-#{Digest::SHA256.hexdigest(Dir.pwd)[0, 8]}")
  short_target = candidate if candidate.size <= 100 && candidate.match?(%r{\A[\w:/.~-]+\z})
end
create_rust_makefile("ferro/crossbeam_channel/ferro_crossbeam_channel") do |r|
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
  ambiguous&.each { |key| r.env["RBCONFIG_#{key}"] = nil }
  if short_target
    r.env["RB_SYS_CARGO_TARGET_DIR"] = short_target
    r.rubygems_clean_dirs += [short_target]
  end
end

# The system's loader looks for crossbeam-channel's shared library in the
# extension's folder, so make copies the library beside the extension, and
# make install puts it where it puts the extension, in a RubyGems install
# and in the repository's lib/ alike. The copy is in the build folder,
# which a RubyGems install's clean of Cargo's folders leaves alone. Cargo
# leaves the library where it leaves the extension, under the name Cargo
# gives a dylib, since the crate is a path package. rb-sys's library stays
# where ferro-rb_sys put it.
File.open("Makefile", "a") do |makefile|
  makefile.puts <<~MAKE

    # crossbeam-channel as a shared library, beside the extension
    # (extconf.rb).
    FERRO_CROSSBEAM_CHANNEL_DYLIB_NAME = $(SOEXT_PREFIX)ferro_crossbeam_channel_dylib.$(SOEXT)
    FERRO_CROSSBEAM_CHANNEL_DYLIB = $(RUSTLIBDIR)/$(FERRO_CROSSBEAM_CHANNEL_DYLIB_NAME)

    ferro-crossbeam_channel-dylib: $(DLLIB)
    \t$(Q) $(COPY) "$(FERRO_CROSSBEAM_CHANNEL_DYLIB)" .

    install-so: ferro-crossbeam_channel-dylib

    install-ferro-crossbeam_channel-dylib: install-so
    \t$(ECHO) installing $(FERRO_CROSSBEAM_CHANNEL_DYLIB_NAME) to $(RUBYARCHDIR)
    \t$(Q) $(MAKEDIRS) $(RUBYARCHDIR)
    \t$(INSTALL_PROG) $(FERRO_CROSSBEAM_CHANNEL_DYLIB_NAME) $(RUBYARCHDIR)

    all: ferro-crossbeam_channel-dylib
    install: install-ferro-crossbeam_channel-dylib
  MAKE
end
