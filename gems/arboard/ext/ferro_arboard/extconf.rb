# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "mkmf"
require "rb_sys/mkmf"

# --locked: build against the Cargo.lock shipped with the gem, the versions
# the repository tested, and fail rather than resolve newer ones.
#
# --features and --no-default-features: Cargo's own flags, which choose
# arboard's wayland-data-control at install, as in gem install
# ferro-arboard -- --features=wayland-data-control, or Bundler's
# build.ferro-arboard setting
# (doc/contributors/design/cargo-features.md). mkmf reads them from the
# arguments RubyGems passes after --, and rb_sys hands them to Cargo, which
# refuses a feature Cargo.toml lacks. Given without =, --features reads as
# true.
#
# --enable-test-hooks: the repository's own compiles pass it
# (tasks/compile.rake), to build the hooks its tests read (the test-hooks
# feature in Cargo.toml). The hooks are off unless the installer passes
# the option (gem install -- --enable-test-hooks, a Bundler build config,
# or CONFIGURE_ARGS reach mkmf), which only the repository's own build
# does (.agents/skills/bind-crate/SKILL.md, Test hooks).
#
# rb_sys's Makefile hands every RbConfig::CONFIG entry to rb-sys's build script
# as RBCONFIG_<key> (rb_sys 0.9.130, cargo_builder.rb, rb_config_env), which
# reads one before RbConfig itself. Windows' names for environment variables
# ignore case, so keys that differ only in case, as CPPFLAGS and cppflags do,
# arrive as one variable with either value. There bindgen got an empty CPPFLAGS
# and lost RubyInstaller's -DSIZEOF_RB_LEN_T=8, binding Ruby 4.1's 64-bit
# lengths as 32 bits (doc/contributors/design/repository.md, "Builds"). rb_sys
# writes no Makefile line for a nil value (mkmf.rb, env_line), and an entry
# the Makefile leaves out, rb-sys reads from RbConfig.
features = arg_config("--features")
abort "--features takes a comma-separated list, as Cargo's does: --features=wayland-data-control" if features == true
if Gem.win_platform?
  ambiguous = RbConfig::CONFIG.keys.group_by(&:downcase).values.select { |keys| keys.size > 1 }.flatten
end
create_rust_makefile("ferro/arboard/ferro_arboard") do |r|
  r.extra_cargo_args += ["--locked"]
  r.extra_cargo_args += ["--no-default-features"] if arg_config("--no-default-features")
  r.features += features.split(",").map(&:strip).reject(&:empty?) if features
  r.features += ["test-hooks"] if enable_config("test-hooks", false)
  ambiguous&.each { |key| r.env["RBCONFIG_#{key}"] = nil }
end
