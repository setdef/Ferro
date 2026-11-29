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
# rb_sys's Makefile hands every RbConfig::CONFIG entry to rb-sys's build
# script as RBCONFIG_<key> (rb_sys 0.9.130, cargo_builder.rb,
# rb_config_env), which reads one before RbConfig itself. Windows' names
# for environment variables ignore case, so keys that differ only in case,
# as CPPFLAGS and cppflags do, arrive as one variable with either value.
# There bindgen got an empty CPPFLAGS and lost RubyInstaller's
# -DSIZEOF_RB_LEN_T=8, binding Ruby 4.1's 64-bit lengths as 32 bits
# (doc/contributors/design/repository.md, "Builds";
# doc/contributors/design/gems/time.md, "Builds and dependencies"). rb_sys
# writes no Makefile line for a nil value (mkmf.rb, env_line), and an entry
# the Makefile leaves out, rb-sys reads from RbConfig.
#
# --features and --no-default-features: Cargo's own flags, which choose
# time's large-dates at install, as in gem install ferro-time --
# --features=large-dates, or Bundler's build.ferro-time setting
# (doc/contributors/design/cargo-features.md). mkmf reads them from the
# arguments RubyGems passes after --, and rb_sys hands them to Cargo, which
# refuses a feature Cargo.toml lacks. Given without =, --features reads as
# true.
if Gem.win_platform?
  ambiguous = RbConfig::CONFIG.keys.group_by(&:downcase).values.select { |keys| keys.size > 1 }.flatten
end
features = arg_config("--features")
abort "--features takes a comma-separated list, as Cargo's does: --features=large-dates" if features == true
create_rust_makefile("ferro/time/ferro_time") do |r|
  r.extra_cargo_args += ["--locked"]
  r.extra_cargo_args += ["--no-default-features"] if arg_config("--no-default-features")
  r.features += features.split(",").map(&:strip).reject(&:empty?) if features
  ambiguous&.each { |key| r.env["RBCONFIG_#{key}"] = nil }
end
