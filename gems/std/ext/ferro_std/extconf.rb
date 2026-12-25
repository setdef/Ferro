# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "mkmf"
require "rb_sys/mkmf"
require "digest"
require "tmpdir"
require_relative "toolchain"

# Every Ferro gem builds with one rustc, whose shared library of std this
# gem carries for all of them, and on Windows x64 for Rust's gnullvm
# target, so a build with anything else stops here, before Cargo runs
# (FerroStdToolchain).
toolchain = FerroStdToolchain.of
begin
  toolchain.check!
rescue FerroStdToolchain::Refused => e
  abort e.message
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
# Cargo takes each crate Ferro patches from the gem's vendor folder,
# which a packaged gem ships. In a checkout of the repository, as
# Bundler makes of a git source, vendor/patched_crates.rb writes the
# folder from the submodules and patches at the checkout's root
# (docs/contributors/design/repository.md, "A crate patched in vendor/").
checkout = File.expand_path("../../../..", __dir__)
patched_crates = File.join(checkout, "vendor", "patched_crates.rb")
if File.file?(File.join(checkout, ".gitmodules")) && File.file?(patched_crates)
  require patched_crates
  begin
    PatchedCrates.new(root: checkout).write(File.expand_path("../..", __dir__))
  rescue PatchedCrates::Failure => e
    abort "#{e.message}\nA Gemfile line that installs the gem from git needs submodules: true."
  end
end
create_rust_makefile("ferro/std/ferro_std") do |r|
  r.extra_cargo_args += ["--locked"]
  # rb_sys passes these after its own, to the extension's crate alone,
  # since they follow `cargo rustc --`. A crate it depends on stays an
  # rlib, linked into the extension.
  r.extra_rustc_args += toolchain.rustc_args
  r.target = toolchain.target if toolchain.target
  ambiguous&.each { |key| r.env["RBCONFIG_#{key}"] = nil }
  if short_target
    r.env["RB_SYS_CARGO_TARGET_DIR"] = short_target
    r.rubygems_clean_dirs += [short_target]
  end
end

# The system's loader looks for std's shared library in the extension's
# folder, so make copies the library beside the extension, and make
# install puts it where it puts the extension, in a RubyGems install and in
# the repository's lib/ alike. The copy is in the build folder, which a
# RubyGems install's clean of Cargo's folders leaves alone.
std = File.expand_path(toolchain.std)
File.open("Makefile", "a") do |makefile|
  makefile.puts <<~MAKE

    # Rust's standard library as a shared library, beside the extension
    # (extconf.rb).
    FERRO_STD_LIB = #{std}
    FERRO_STD_NAME = #{File.basename(std)}

    ferro-std-lib: $(DLLIB)
    \t$(Q) $(COPY) "$(FERRO_STD_LIB)" .

    install-so: ferro-std-lib

    install-ferro-std-lib: install-so
    \t$(ECHO) installing $(FERRO_STD_NAME) to $(RUBYARCHDIR)
    \t$(Q) $(MAKEDIRS) $(RUBYARCHDIR)
    \t$(INSTALL_PROG) $(FERRO_STD_NAME) $(RUBYARCHDIR)

    all: ferro-std-lib
    install: install-ferro-std-lib
  MAKE
end
