# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Zlib OR Apache-2.0 OR MIT
#++

# Only the Ferro gems on macOS use objc2-app-kit, so there is nothing to build
# anywhere else. RubyGems installs a gem's dependencies whatever the system,
# so it runs this file there too. It ends before it loads or checks
# anything, without writing a Makefile, and RubyGems then skips make
# (Gem::Ext::Builder::NoMakefileError), so the install doesn't need Rust,
# libclang, or make (docs/contributors/design/repository.md, "A crate
# that only some systems use").
unless RbConfig::CONFIG["host_os"].include?("darwin")
  puts "ferro-objc2_app_kit has nothing to build here: only the Ferro gems on macOS use objc2-app-kit"
  exit
end

require "mkmf"
require "rb_sys/mkmf"
require "yaml"

# The extension and objc2-app-kit's shared library run on the shared library
# of std that ferro-std carries, so they build with ferro-std's toolchain. The
# extension reaches Ruby through magnus, whose shared library ferro-magnus
# carries, on the shared libraries of rb-sys and bytes that ferro-rb_sys and
# ferro-bytes carry, and objc2-app-kit's library takes objc2, block2, libc,
# bitflags, dispatch2, objc2-core-foundation, objc2-foundation,
# objc2-core-graphics, and objc2-uniform-type-identifiers from the shared
# libraries of ferro-objc2, ferro-block2, ferro-libc, ferro-bitflags,
# ferro-dispatch2, ferro-objc2_core_foundation, ferro-objc2_foundation,
# ferro-objc2_core_graphics, and ferro-objc2_uniform_type_identifiers. So they
# compile against the library crates of those twelve gems and the patched
# magnus that ferro-magnus holds
# (gems/objc2_app_kit/docs/contributors/design.md). Each of the thirteen gems
# is the release needs.yml lists, beside this gem in a checkout of the
# repository, as Bundler makes of a git source, or else installed, as RubyGems
# installs a dependency before the gem that needs it. ferro-std's
# FerroStdNeeds finds a needed gem by that rule, so extconf.rb finds ferro-std
# by it first, to load the class (gems/std/docs/contributors/design.md,
# "Finding the gems a gem needs").
ferro_std = YAML.safe_load_file(File.join(__dir__, "needs.yml")).fetch("ferro-std")
std_dir = File.expand_path("../../../std", __dir__)
std_dir = Gem::Specification.find_by_name("ferro-std", "= #{ferro_std}").gem_dir unless File.file?(File.join(std_dir, "ferro-std.gemspec"))
require File.join(std_dir, "ext", "ferro_std", "toolchain")
require File.join(std_dir, "ext", "ferro_std", "needs")
needs = FerroStdNeeds.new("ferro-objc2_app_kit", __dir__)
begin
  rb_sys_dir = needs.dir("ferro-rb_sys")
  bytes_dir = needs.dir("ferro-bytes")
  magnus_dir = needs.dir("ferro-magnus")
  objc2_dir = needs.dir("ferro-objc2")
  block2_dir = needs.dir("ferro-block2")
  libc_dir = needs.dir("ferro-libc")
  bitflags_dir = needs.dir("ferro-bitflags")
  dispatch2_dir = needs.dir("ferro-dispatch2")
  objc2_core_foundation_dir = needs.dir("ferro-objc2_core_foundation")
  objc2_foundation_dir = needs.dir("ferro-objc2_foundation")
  objc2_core_graphics_dir = needs.dir("ferro-objc2_core_graphics")
  objc2_uniform_type_identifiers_dir = needs.dir("ferro-objc2_uniform_type_identifiers")
rescue FerroStdNeeds::Missing => e
  abort e.message
end

toolchain = FerroStdToolchain.of
begin
  toolchain.check!
rescue FerroStdToolchain::Refused => e
  abort "ferro-objc2_app_kit builds with ferro-std #{ferro_std}'s toolchain. #{e.message}"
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
  File.join(objc2_dir, "ext", "ferro_objc2_dylib") => "ext/ferro_objc2_dylib",
  File.join(block2_dir, "ext", "ferro_block2_dylib") => "ext/ferro_block2_dylib",
  File.join(libc_dir, "ext", "ferro_libc_dylib") => "ext/ferro_libc_dylib",
  File.join(bitflags_dir, "ext", "ferro_bitflags_dylib") => "ext/ferro_bitflags_dylib",
  File.join(dispatch2_dir, "ext", "ferro_dispatch2_dylib") => "ext/ferro_dispatch2_dylib",
  File.join(objc2_core_foundation_dir, "ext", "ferro_objc2_core_foundation_dylib") => "ext/ferro_objc2_core_foundation_dylib",
  File.join(objc2_foundation_dir, "ext", "ferro_objc2_foundation_dylib") => "ext/ferro_objc2_foundation_dylib",
  File.join(objc2_core_graphics_dir, "ext", "ferro_objc2_core_graphics_dylib") => "ext/ferro_objc2_core_graphics_dylib",
  File.join(objc2_uniform_type_identifiers_dir, "ext", "ferro_objc2_uniform_type_identifiers_dylib") => "ext/ferro_objc2_uniform_type_identifiers_dylib",
}.each { |source, folder| FerroRbSysLibraryCrate.new(source:, folder:).write(gem_dir) }

# --locked: build against the Cargo.lock shipped with the gem, the versions
# the repository tested, and fail rather than resolve newer ones.
create_rust_makefile("ferro/objc2_app_kit/ferro_objc2_app_kit") do |r|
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

# dyld looks for objc2-app-kit's shared library in the
# extension's folder, so make copies the library beside the extension, and
# make install puts it where it puts the extension, in a RubyGems install
# and in the repository's lib/ alike. The copy is in the build folder,
# which a RubyGems install's clean of Cargo's folders leaves alone. Cargo
# leaves the library where it leaves the extension, under the name Cargo
# gives a dylib, since the crate is a path package. rb-sys's library stays
# where ferro-rb_sys put it.
File.open("Makefile", "a") do |makefile|
  makefile.puts <<~MAKE

    # objc2-app-kit as a shared library, beside the extension
    # (extconf.rb).
    FERRO_OBJC2_APP_KIT_DYLIB_NAME = $(SOEXT_PREFIX)ferro_objc2_app_kit_dylib.$(SOEXT)
    FERRO_OBJC2_APP_KIT_DYLIB = $(RUSTLIBDIR)/$(FERRO_OBJC2_APP_KIT_DYLIB_NAME)

    ferro-objc2_app_kit-dylib: $(DLLIB)
    \t$(Q) $(COPY) "$(FERRO_OBJC2_APP_KIT_DYLIB)" .

    install-so: ferro-objc2_app_kit-dylib

    install-ferro-objc2_app_kit-dylib: install-so
    \t$(ECHO) installing $(FERRO_OBJC2_APP_KIT_DYLIB_NAME) to $(RUBYARCHDIR)
    \t$(Q) $(MAKEDIRS) $(RUBYARCHDIR)
    \t$(INSTALL_PROG) $(FERRO_OBJC2_APP_KIT_DYLIB_NAME) $(RUBYARCHDIR)

    all: ferro-objc2_app_kit-dylib
    install: install-ferro-objc2_app_kit-dylib
  MAKE
end
