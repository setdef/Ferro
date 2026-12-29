# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0 OR MIT
#++

require "mkmf"
require "rb_sys/mkmf"
require "digest"
require "tmpdir"
require "yaml"

# The extension and global-hotkey's shared library run on the shared library
# of std that ferro-std carries, so they build with ferro-std's toolchain.
# Both reach Ruby through magnus, whose shared library ferro-magnus carries,
# on the shared libraries of rb-sys and bytes that ferro-rb_sys and
# ferro-bytes carry, and global-hotkey's library takes each crate it shares
# with another gem from the library of that crate's gem. So they compile
# against the library crates of those gems and the patched magnus that
# ferro-magnus holds
# (gems/global_hotkey/docs/contributors/design.md, "The crates"). Each gem
# needs.yml lists is the release it lists, beside this gem in a checkout of
# the repository, as Bundler makes of a git source, or else installed, as
# RubyGems installs a dependency before the gem that needs it. ferro-std's
# FerroStdNeeds finds a needed gem by that rule, so extconf.rb finds
# ferro-std by it first, to load the class
# (gems/std/docs/contributors/design.md, "Finding the gems a gem needs").
ferro_std = YAML.safe_load_file(File.join(__dir__, "needs.yml")).fetch("ferro-std")
std_dir = File.expand_path("../../../std", __dir__)
std_dir = Gem::Specification.find_by_name("ferro-std", "= #{ferro_std}").gem_dir unless File.file?(File.join(std_dir, "ferro-std.gemspec"))
require File.join(std_dir, "ext", "ferro_std", "toolchain")
require File.join(std_dir, "ext", "ferro_std", "needs")
needs = FerroStdNeeds.new("ferro-global_hotkey", __dir__)
begin
  rb_sys_dir = needs.dir("ferro-rb_sys")
  bytes_dir = needs.dir("ferro-bytes")
  magnus_dir = needs.dir("ferro-magnus")
  bitflags_dir = needs.dir("ferro-bitflags")
  crossbeam_utils_dir = needs.dir("ferro-crossbeam_utils")
  crossbeam_channel_dir = needs.dir("ferro-crossbeam_channel")
  once_cell_dir = needs.dir("ferro-once_cell")
  thiserror_dir = needs.dir("ferro-thiserror")
  rustix_dir = needs.dir("ferro-rustix")
  x11rb_dir = needs.dir("ferro-x11rb")
  objc2_dir = needs.dir("ferro-objc2")
  block2_dir = needs.dir("ferro-block2")
  libc_dir = needs.dir("ferro-libc")
  dispatch2_dir = needs.dir("ferro-dispatch2")
  objc2_core_foundation_dir = needs.dir("ferro-objc2_core_foundation")
  objc2_foundation_dir = needs.dir("ferro-objc2_foundation")
  objc2_core_graphics_dir = needs.dir("ferro-objc2_core_graphics")
  objc2_uniform_type_identifiers_dir = needs.dir("ferro-objc2_uniform_type_identifiers")
  objc2_app_kit_dir = needs.dir("ferro-objc2_app_kit")
rescue FerroStdNeeds::Missing => e
  abort e.message
end

toolchain = FerroStdToolchain.of
begin
  toolchain.check!
rescue FerroStdToolchain::Refused => e
  abort "ferro-global_hotkey builds with ferro-std #{ferro_std}'s toolchain. #{e.message}"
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
  File.join(crossbeam_utils_dir, "ext", "ferro_crossbeam_utils_dylib") => "ext/ferro_crossbeam_utils_dylib",
  File.join(crossbeam_channel_dir, "ext", "ferro_crossbeam_channel_dylib") => "ext/ferro_crossbeam_channel_dylib",
  File.join(once_cell_dir, "ext", "ferro_once_cell_dylib") => "ext/ferro_once_cell_dylib",
  File.join(thiserror_dir, "ext", "ferro_thiserror_dylib") => "ext/ferro_thiserror_dylib",
  File.join(rustix_dir, "ext", "ferro_rustix_dylib") => "ext/ferro_rustix_dylib",
  File.join(x11rb_dir, "ext", "ferro_x11rb_dylib") => "ext/ferro_x11rb_dylib",
  File.join(objc2_dir, "ext", "ferro_objc2_dylib") => "ext/ferro_objc2_dylib",
  File.join(block2_dir, "ext", "ferro_block2_dylib") => "ext/ferro_block2_dylib",
  File.join(libc_dir, "ext", "ferro_libc_dylib") => "ext/ferro_libc_dylib",
  File.join(dispatch2_dir, "ext", "ferro_dispatch2_dylib") => "ext/ferro_dispatch2_dylib",
  File.join(objc2_core_foundation_dir, "ext", "ferro_objc2_core_foundation_dylib") => "ext/ferro_objc2_core_foundation_dylib",
  File.join(objc2_foundation_dir, "ext", "ferro_objc2_foundation_dylib") => "ext/ferro_objc2_foundation_dylib",
  File.join(objc2_core_graphics_dir, "ext", "ferro_objc2_core_graphics_dylib") => "ext/ferro_objc2_core_graphics_dylib",
  File.join(objc2_uniform_type_identifiers_dir, "ext", "ferro_objc2_uniform_type_identifiers_dylib") => "ext/ferro_objc2_uniform_type_identifiers_dylib",
  File.join(objc2_app_kit_dir, "ext", "ferro_objc2_app_kit_dylib") => "ext/ferro_objc2_app_kit_dylib",
}.each { |source, folder| FerroRbSysLibraryCrate.new(source:, folder:).write(gem_dir) }

# --locked: build against the Cargo.lock shipped with the gem, the versions
# the repository tested, and fail rather than resolve newer ones.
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
# (docs/contributors/design/repository.md, "Builds").
# rb_sys writes no Makefile line for a nil
# value (mkmf.rb, env_line), and an entry the Makefile leaves out, rb-sys
# reads from RbConfig.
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
create_rust_makefile("ferro/global_hotkey/ferro_global_hotkey") do |r|
  r.extra_cargo_args += ["--locked"]
  r.features += ["test-hooks"] if enable_config("test-hooks", false)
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

# The system's loader looks for global-hotkey's shared library in the
# extension's folder, so make copies the library beside the extension, and
# make install puts it where it puts the extension, in a RubyGems install
# and in the repository's lib/ alike. The copy is in the build folder,
# which a RubyGems install's clean of Cargo's folders leaves alone. Cargo
# leaves the library where it leaves the extension, under the name Cargo
# gives a dylib, since the crate is a path package. The libraries of the
# other gems stay where those gems put them.
File.open("Makefile", "a") do |makefile|
  makefile.puts <<~MAKE

    # global-hotkey as a shared library, beside the extension
    # (extconf.rb).
    FERRO_GLOBAL_HOTKEY_DYLIB_NAME = $(SOEXT_PREFIX)ferro_global_hotkey_dylib.$(SOEXT)
    FERRO_GLOBAL_HOTKEY_DYLIB = $(RUSTLIBDIR)/$(FERRO_GLOBAL_HOTKEY_DYLIB_NAME)

    ferro-global-hotkey-dylib: $(DLLIB)
    \t$(Q) $(COPY) "$(FERRO_GLOBAL_HOTKEY_DYLIB)" .

    install-so: ferro-global-hotkey-dylib

    install-ferro-global-hotkey-dylib: install-so
    \t$(ECHO) installing $(FERRO_GLOBAL_HOTKEY_DYLIB_NAME) to $(RUBYARCHDIR)
    \t$(Q) $(MAKEDIRS) $(RUBYARCHDIR)
    \t$(INSTALL_PROG) $(FERRO_GLOBAL_HOTKEY_DYLIB_NAME) $(RUBYARCHDIR)

    all: ferro-global-hotkey-dylib
    install: install-ferro-global-hotkey-dylib
  MAKE
end
