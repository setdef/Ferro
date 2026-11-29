# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT
#++

require "mkmf"
require "rb_sys/mkmf"

# --locked: build against the Cargo.lock shipped with the gem, the versions
# the repository tested, and fail rather than resolve newer ones.
#
# --features and --no-default-features: Cargo's own flags, which choose
# rfd's backend at install, as in gem install ferro-rfd --
# --no-default-features --features=gtk3, or Bundler's build.ferro-rfd
# setting (doc/contributors/design/cargo-features.md). mkmf reads them from
# the arguments RubyGems passes after --, and rb_sys hands them to Cargo,
# which refuses a feature Cargo.toml lacks, as rfd's build.rs refuses
# anything but one backend. Given without =, --features reads as true.
features = arg_config("--features")
abort "--features takes a comma-separated list, as Cargo's does: --features=gtk3" if features == true
create_rust_makefile("ferro/rfd/ferro_rfd") do |r|
  r.extra_cargo_args += ["--locked"]
  r.extra_cargo_args += ["--no-default-features"] if arg_config("--no-default-features")
  r.features += features.split(",").map(&:strip).reject(&:empty?) if features
end
