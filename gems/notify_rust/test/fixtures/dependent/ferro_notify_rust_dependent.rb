# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

# What a gem that uses ferro-notify_rust's library does before it loads its
# extension (gems/notify_rust/docs/contributors/design.md, "A gem that uses
# ferro-notify_rust"): test/dependent_extension.rb puts this file beside the
# extension it built, with the records of what it built it with. macOS's library
# is built on time's, so there it checks ferro-time's features too.
require "ferro/notify_rust"
features = Ferro::Std.const_get(:LibraryFeatures)
features.read("ferro-notify_rust", __dir__).check!("ferro-notify_rust_dependent", Ferro::NotifyRust::FEATURES)
if RbConfig::CONFIG["host_os"].include?("darwin")
  features.read("ferro-time", __dir__).check!("ferro-notify_rust_dependent", Ferro::Time::FEATURES)
end
require_relative "dependent"
