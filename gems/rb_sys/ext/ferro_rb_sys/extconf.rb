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

# The extension and rb-sys's shared library run on the shared library of
# std that ferro-std carries, so they build with ferro-std's toolchain:
# the one rustc release every Ferro gem builds with, and on Windows x64,
# Rust's gnullvm target and llvm-mingw's clang
# (gems/std/docs/contributors/design.md, "A gem that uses ferro-std").
# ferro-std is the release needs.yml names, beside this gem in a checkout
# of the repository, as Bundler makes of a git source, or else installed,
# as RubyGems installs a dependency before the gem that needs it.
ferro_std = YAML.safe_load_file(File.join(__dir__, "needs.yml")).fetch("ferro-std")
beside = File.expand_path("../../../std", __dir__)
std_dir = if File.file?(File.join(beside, "ferro-std.gemspec"))
  beside
else
  begin
    Gem::Specification.find_by_name("ferro-std", "= #{ferro_std}").gem_dir
  rescue Gem::MissingSpecError
    abort "ferro-rb_sys builds with ferro-std #{ferro_std}'s toolchain, and RubyGems finds no ferro-std #{ferro_std}. " \
      "Install it first: gem install ferro-std -v #{ferro_std}"
  end
end
require File.join(std_dir, "ext", "ferro_std", "toolchain")

toolchain = FerroStdToolchain.of
begin
  toolchain.check!
rescue FerroStdToolchain::Refused => e
  abort "ferro-rb_sys builds with ferro-std #{ferro_std}'s toolchain. #{e.message}"
end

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
create_rust_makefile("ferro/rb_sys/ferro_rb_sys") do |r|
  r.extra_cargo_args += ["--locked"]
  # rb_sys passes these after its own, to the extension's crate alone,
  # since they follow `cargo rustc --`.
  r.extra_rustc_args += toolchain.rustc_args
  # rb-sys's shared library is a crate the extension depends on, which
  # those arguments don't reach, and rustc links a dylib with std as a
  # shared library only when told to. rb_sys hands these to every crate
  # the build compiles, as RUSTFLAGS, which Cargo leaves out of the names
  # it gives rb-sys's symbols (gems/rb_sys/docs/contributors/design.md,
  # "How the libraries are linked").
  r.extra_rustflags += %w[-C prefer-dynamic]
  r.target = toolchain.target if toolchain.target
  ambiguous&.each { |key| r.env["RBCONFIG_#{key}"] = nil }
  if short_target
    r.env["RB_SYS_CARGO_TARGET_DIR"] = short_target
    r.rubygems_clean_dirs += [short_target]
  end
end

# The system's loader looks for rb-sys's shared library in the extension's
# folder, so make copies the library beside the extension, and make install
# puts it where it puts the extension, in a RubyGems install and in the
# repository's lib/ alike. The copy is in the build folder, which a
# RubyGems install's clean of Cargo's folders leaves alone. Cargo leaves the
# library where it leaves the extension, under the name Cargo gives a
# dylib, since the crate is a path package.
File.open("Makefile", "a") do |makefile|
  makefile.puts <<~MAKE

    # rb-sys as a shared library, beside the extension (extconf.rb).
    FERRO_RB_SYS_DYLIB_NAME = $(SOEXT_PREFIX)ferro_rb_sys_dylib.$(SOEXT)
    FERRO_RB_SYS_DYLIB = $(RUSTLIBDIR)/$(FERRO_RB_SYS_DYLIB_NAME)

    ferro-rb_sys-dylib: $(DLLIB)
    \t$(Q) $(COPY) "$(FERRO_RB_SYS_DYLIB)" .

    install-so: ferro-rb_sys-dylib

    install-ferro-rb_sys-dylib: install-so
    \t$(ECHO) installing $(FERRO_RB_SYS_DYLIB_NAME) to $(RUBYARCHDIR)
    \t$(Q) $(MAKEDIRS) $(RUBYARCHDIR)
    \t$(INSTALL_PROG) $(FERRO_RB_SYS_DYLIB_NAME) $(RUBYARCHDIR)

    all: ferro-rb_sys-dylib
    install: install-ferro-rb_sys-dylib
  MAKE
end
