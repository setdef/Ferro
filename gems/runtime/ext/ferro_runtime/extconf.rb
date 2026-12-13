# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "mkmf"
require "rb_sys/mkmf"
require_relative "build"

# Every Ferro gem builds with one rustc, and ferro-runtime on Windows x64
# with Rust's gnullvm target, so a build with anything else stops here,
# before Cargo runs (FerroRuntimeToolchain). In a checkout of the
# repository, as Bundler makes of a git source, the crates Ferro patches are
# written into the gem's vendor folder first
# (docs/contributors/design/repository.md, "A crate patched in vendor/").
build = FerroRuntimeBuild.new(File.expand_path("../..", __dir__))
toolchain = build.toolchain
begin
  toolchain.check!
  build.write_patched_crates
rescue FerroRuntimeBuild::Refused => e
  abort e.message
end
# The crates' build scripts set every link argument, so Cargo builds the
# extension as for any Rust program, with `cargo build`, and none of the
# arguments rb_sys would pass for Ruby's own C compiler, which on Windows
# x64 is a GCC that can't link for gnullvm
# (gems/runtime/docs/contributors/design.md, "How Cargo is run").
create_rust_makefile("ferro/runtime/ferro_runtime") { |r| build.configure(r) }
build.finish_makefile!

# The extension loads the shared library and the standard library from its
# own folder, so make copies both beside the extension, and make install
# puts them where it puts the extension. The copies are in the build folder,
# which a RubyGems install's clean of Cargo's folders leaves alone.
# A pattern reads a backslash as an escape, and rustc prints a Windows
# folder with them, so the folder is the glob's base, not its pattern.
std = Dir.glob("{lib,}std-*.{so,dylib,dll}", base: toolchain.target_libdir).first
abort "rustc's target-libdir, #{toolchain.target_libdir}, holds no shared standard library" unless std
std = File.join(toolchain.target_libdir, std)

File.open("Makefile", "a") do |makefile|
  makefile.puts <<~MAKE

    # ferro-runtime's shared libraries, beside the extension (extconf.rb).
    RUNTIME_CORE = $(RUSTLIBDIR)/$(SOEXT_PREFIX)ferro_runtime_core.$(SOEXT)
    RUNTIME_STD = #{std}
    RUNTIME_LIBS = $(SOEXT_PREFIX)ferro_runtime_core.$(SOEXT) #{File.basename(std)}

    shared-libs: $(DLLIB)
    \t$(Q) $(COPY) "$(RUNTIME_CORE)" .
    \t$(Q) $(COPY) "$(RUNTIME_STD)" .

    install-so: shared-libs

    install-shared-libs: install-so
    \t$(ECHO) installing $(RUNTIME_LIBS) to $(RUBYARCHDIR)
    \t$(Q) $(MAKEDIRS) $(RUBYARCHDIR)
    \t$(INSTALL_PROG) $(RUNTIME_LIBS) $(RUBYARCHDIR)

    all: shared-libs
    install: install-shared-libs
  MAKE
end
