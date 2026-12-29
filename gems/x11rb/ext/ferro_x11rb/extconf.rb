# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

# Only the Ferro gems on Linux use x11rb, so there is nothing to build
# anywhere else. RubyGems installs a gem's dependencies whatever the system,
# so it runs this file there too. It ends before it loads or checks
# anything, without writing a Makefile, and RubyGems then skips make
# (Gem::Ext::Builder::NoMakefileError), so the install doesn't need Rust,
# libclang, or make (docs/contributors/design/repository.md, "A crate
# that only some systems use").
unless RbConfig::CONFIG["host_os"].match?(/linux/)
  puts "ferro-x11rb has nothing to build here: only the Ferro gems on Linux use x11rb"
  exit
end

require "mkmf"
require "rb_sys/mkmf"
require "yaml"

# The extension and x11rb's shared library run on the shared library of
# std that ferro-std carries, so they build with ferro-std's toolchain, and
# the extension reaches Ruby through magnus, whose shared library
# ferro-magnus carries, on the shared libraries of rb-sys and bytes that
# ferro-rb_sys and ferro-bytes carry, and x11rb's library takes
# rustix and bitflags from the shared libraries of ferro-rustix and
# ferro-bitflags. So they compile
# against the library crates of those gems and the patched magnus that
# ferro-magnus holds (gems/x11rb/docs/contributors/design.md). Each gem is
# the release needs.yml lists, beside this gem in a checkout of the
# repository, as Bundler makes of a git source, or else installed, as
# RubyGems installs a dependency before the gem that needs it. ferro-std's
# FerroStdNeeds finds a needed gem by that rule, so extconf.rb finds
# ferro-std by it first, to load the class
# (gems/std/docs/contributors/design.md, "Finding the gems a gem needs").
ferro_std = YAML.safe_load_file(File.join(__dir__, "needs.yml")).fetch("ferro-std")
std_dir = File.expand_path("../../../std", __dir__)
std_dir = Gem::Specification.find_by_name("ferro-std", "= #{ferro_std}").gem_dir unless File.file?(File.join(std_dir, "ferro-std.gemspec"))
require File.join(std_dir, "ext", "ferro_std", "toolchain")
require File.join(std_dir, "ext", "ferro_std", "needs")
needs = FerroStdNeeds.new("ferro-x11rb", __dir__)
begin
  rb_sys_dir = needs.dir("ferro-rb_sys")
  bytes_dir = needs.dir("ferro-bytes")
  magnus_dir = needs.dir("ferro-magnus")
  bitflags_dir = needs.dir("ferro-bitflags")
  rustix_dir = needs.dir("ferro-rustix")
rescue FerroStdNeeds::Missing => e
  abort e.message
end

toolchain = FerroStdToolchain.of
begin
  toolchain.check!
rescue FerroStdToolchain::Refused => e
  abort "ferro-x11rb builds with ferro-std #{ferro_std}'s toolchain. #{e.message}"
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
  File.join(magnus_dir, "vendor", "magnus_magnus") => "vendor/magnus_magnus",
  File.join(bitflags_dir, "ext", "ferro_bitflags_dylib") => "ext/ferro_bitflags_dylib",
  File.join(rustix_dir, "ext", "ferro_rustix_dylib") => "ext/ferro_rustix_dylib",
}.each { |source, folder| FerroRbSysLibraryCrate.new(source:, folder:).write(gem_dir) }

# --locked: build against the Cargo.lock shipped with the gem, the versions
# the repository tested, and fail rather than resolve newer ones.
create_rust_makefile("ferro/x11rb/ferro_x11rb") do |r|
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
end

# The loader looks for x11rb's shared library in the extension's
# folder, so make copies the library beside the extension, and make install
# puts it where it puts the extension, in a RubyGems install and in the
# repository's lib/ alike. The copy is in the build folder, which a RubyGems
# install's clean of Cargo's folders leaves alone. Cargo leaves the library
# where it leaves the extension, under the name Cargo gives a dylib, since
# the crate is a path package. rb-sys's library stays where ferro-rb_sys put
# it.
File.open("Makefile", "a") do |makefile|
  makefile.puts <<~MAKE

    # x11rb as a shared library, beside the extension
    # (extconf.rb).
    FERRO_RUSTIX_DYLIB_NAME = $(SOEXT_PREFIX)ferro_x11rb_dylib.$(SOEXT)
    FERRO_RUSTIX_DYLIB = $(RUSTLIBDIR)/$(FERRO_RUSTIX_DYLIB_NAME)

    ferro-x11rb-dylib: $(DLLIB)
    \t$(Q) $(COPY) "$(FERRO_RUSTIX_DYLIB)" .

    install-so: ferro-x11rb-dylib

    install-ferro-x11rb-dylib: install-so
    \t$(ECHO) installing $(FERRO_RUSTIX_DYLIB_NAME) to $(RUBYARCHDIR)
    \t$(Q) $(MAKEDIRS) $(RUBYARCHDIR)
    \t$(INSTALL_PROG) $(FERRO_RUSTIX_DYLIB_NAME) $(RUBYARCHDIR)

    all: ferro-x11rb-dylib
    install: install-ferro-x11rb-dylib
  MAKE
end
