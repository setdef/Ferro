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

# The extension and image's shared library run on the shared library of
# std that ferro-std carries, so they build with ferro-std's toolchain.
# The extension reaches Ruby through magnus, whose shared library
# ferro-magnus carries, and image's library takes each crate below image
# that has a gem from that gem's shared library. So both compile against
# the library crates of the gems that needs.yml lists and the patched
# magnus that ferro-magnus holds
# (gems/image/docs/contributors/design.md, "Crates below image").
# Each of those gems is the release needs.yml lists, beside this gem in a
# checkout of the repository, as Bundler makes of a git source, or else
# installed, as RubyGems installs a dependency before the gem that needs
# it. ferro-std's FerroStdNeeds finds a needed gem by that rule, so
# extconf.rb finds ferro-std by it first, to load the class
# (gems/std/docs/contributors/design.md, "Finding the gems a gem needs").
ferro_std = YAML.safe_load_file(File.join(__dir__, "needs.yml")).fetch("ferro-std")
std_dir = File.expand_path("../../../std", __dir__)
std_dir = Gem::Specification.find_by_name("ferro-std", "= #{ferro_std}").gem_dir unless File.file?(File.join(std_dir, "ferro-std.gemspec"))
require File.join(std_dir, "ext", "ferro_std", "toolchain")
require File.join(std_dir, "ext", "ferro_std", "needs")
needs = FerroStdNeeds.new("ferro-image", __dir__)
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
  abort "ferro-image builds with ferro-std #{ferro_std}'s toolchain. #{e.message}"
end

# magnus's path in this workspace is hashed into the names of its symbols,
# so the patched magnus goes where ferro-magnus holds it
# (gems/magnus/docs/contributors/design.md, "magnus's path"). Each other
# gem's library crate is at ext/ferro_<name>_dylib, the path it has there.
gem_dir = File.expand_path("../..", __dir__)
require File.join(dirs.fetch("ferro-rb_sys"), "ext", "ferro_rb_sys", "library_crate")
FerroRbSysLibraryCrate.new.write(gem_dir)
dirs.except("ferro-rb_sys").each do |name, dir|
  folder = "ext/#{name.tr('-', '_')}_dylib"
  FerroRbSysLibraryCrate.new(source: File.join(dir, folder), folder:).write(gem_dir)
end
magnus = "vendor/magnus_magnus"
FerroRbSysLibraryCrate.new(source: File.join(dirs.fetch("ferro-magnus"), magnus), folder: magnus).write(gem_dir)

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
create_rust_makefile("ferro/image/ferro_image") do |r|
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

# The system's loader looks for image's shared library in the
# extension's folder, so make copies the library beside the extension, and
# make install puts it where it puts the extension, in a RubyGems install
# and in the repository's lib/ alike. The copy is in the build folder,
# which a RubyGems install's clean of Cargo's folders leaves alone. Cargo
# leaves the library where it leaves the extension, under the name Cargo
# gives a dylib, since the crate is a path package. rb-sys's library stays
# where ferro-rb_sys put it.
File.open("Makefile", "a") do |makefile|
  makefile.puts <<~MAKE

    # image as a shared library, beside the extension
    # (extconf.rb).
    FERRO_IMAGE_DYLIB_NAME = $(SOEXT_PREFIX)ferro_image_dylib.$(SOEXT)
    FERRO_IMAGE_DYLIB = $(RUSTLIBDIR)/$(FERRO_IMAGE_DYLIB_NAME)

    ferro-image-dylib: $(DLLIB)
    \t$(Q) $(COPY) "$(FERRO_IMAGE_DYLIB)" .

    install-so: ferro-image-dylib

    install-ferro-image-dylib: install-so
    \t$(ECHO) installing $(FERRO_IMAGE_DYLIB_NAME) to $(RUBYARCHDIR)
    \t$(Q) $(MAKEDIRS) $(RUBYARCHDIR)
    \t$(INSTALL_PROG) $(FERRO_IMAGE_DYLIB_NAME) $(RUBYARCHDIR)

    all: ferro-image-dylib
    install: install-ferro-image-dylib
  MAKE
end
