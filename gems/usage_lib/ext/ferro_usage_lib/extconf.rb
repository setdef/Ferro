# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "mkmf"
require "rb_sys/mkmf"
require "digest"
require "tmpdir"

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
#
# --enable-test-hooks: the repository's own compiles pass it
# (tasks/compile.rake), to build the hooks its tests read (the test-hooks
# feature in Cargo.toml). The hooks are off unless the installer passes
# the option (gem install -- --enable-test-hooks, a Bundler build config,
# or CONFIGURE_ARGS reach mkmf), which only the repository's own build
# does (.agents/skills/bind-crate/SKILL.md, Test hooks).
#
# --features and --no-default-features: Cargo's own flags, which choose
# usage-lib's validation or unstable_choices_env, or leave its renderers
# out, at install, as in gem install ferro-usage_lib --
# --features=validation, or Bundler's
# build.ferro-usage_lib setting (docs/contributors/design/cargo-features.md).
# mkmf reads them from the arguments RubyGems passes after --, and rb_sys
# hands them to Cargo, which refuses a feature Cargo.toml lacks. Given
# without =, --features reads as true.
if Gem.win_platform?
  ambiguous = RbConfig::CONFIG.keys.group_by(&:downcase).values.select { |keys| keys.size > 1 }.flatten
end
features = arg_config("--features")
abort "--features takes a comma-separated list, as Cargo's does: --features=validation" if features == true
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
create_rust_makefile("ferro/usage_lib/ferro_usage_lib") do |r|
  r.extra_cargo_args += ["--locked"]
  r.extra_cargo_args += ["--no-default-features"] if arg_config("--no-default-features")
  r.features += ["test-hooks"] if enable_config("test-hooks", false)
  r.features += features.split(",").map(&:strip).reject(&:empty?) if features
  ambiguous&.each { |key| r.env["RBCONFIG_#{key}"] = nil }
  if short_target
    r.env["RB_SYS_CARGO_TARGET_DIR"] = short_target
    r.rubygems_clean_dirs += [short_target]
  end
end
