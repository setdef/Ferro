# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "mkmf"
require "rb_sys/mkmf"
require "digest"
require "tmpdir"
require_relative "toolchain"

# Every Ferro gem builds with one rustc, and ferro-runtime on Windows x64
# with Rust's gnullvm target, so a build with anything else stops here,
# before Cargo runs (FerroRuntimeToolchain).
toolchain = FerroRuntimeToolchain.of
begin
  toolchain.check!
rescue FerroRuntimeToolchain::Refused => e
  abort e.message
end

# rb_sys's Makefile hands every RbConfig::CONFIG entry to rb-sys's build
# script as RBCONFIG_<key>, and Windows' names for environment variables
# ignore case, so keys that differ only in case arrive as one variable
# with either value, and bindgen lost RubyInstaller's -DSIZEOF_RB_LEN_T=8
# (docs/contributors/design/repository.md, "Builds"; ferro-dirs's
# extconf.rb says more).
if Gem.win_platform?
  ambiguous = RbConfig::CONFIG.keys.group_by(&:downcase).values.select { |keys| keys.size > 1 }.flatten
end
# MinGW's archiver fails on a path of 260 characters or more, so a deep
# ./target builds in a short folder instead
# (docs/contributors/design/repository.md, "Long paths on Windows").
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
create_rust_makefile("ferro/runtime/ferro_runtime") do |r|
  # The crates' build scripts set every link argument, so Cargo builds the
  # extension as for any Rust program, with `cargo build`, and none of the
  # arguments rb_sys would pass for Ruby's own C compiler, which on Windows
  # x64 is a GCC that can't link for gnullvm
  # (gems/runtime/docs/contributors/design.md, "How Cargo is run").
  r.use_cargo_build = true
  r.extra_cargo_args += ["--locked"]
  r.target = toolchain.target if toolchain.target
  ambiguous&.each { |key| r.env["RBCONFIG_#{key}"] = nil }
  if short_target
    r.env["RB_SYS_CARGO_TARGET_DIR"] = short_target
    r.rubygems_clean_dirs += [short_target]
  end
end

# With use_cargo_build, rb_sys 0.9.130 builds its command as
# "cargo build ..." and then puts the manifest and RB_SYS_EXTRA_CARGO_ARGS
# in only where the command starts "cargo rustc" (mkmf.rb:168-181,
# cargo_builder.rb:68-71), so Cargo ran in the build folder, found no
# Cargo.toml, and would not have had --locked. The Makefile's command gets
# both here.
makefile = File.read("Makefile")
cargo = makefile.sub!(/^\tcargo build /,
  "\t$(CARGO) build $(RB_SYS_EXTRA_CARGO_ARGS) --manifest-path $(RB_SYS_CARGO_MANIFEST_DIR)/Cargo.toml ")
abort "rb_sys wrote no \"cargo build\" command into the Makefile" unless cargo
File.write("Makefile", makefile)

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
