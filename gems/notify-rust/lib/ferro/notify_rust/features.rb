# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "ferro/notify_rust/ferro_notify_rust"

module Ferro
  module NotifyRust
    # The Cargo features of notify-rust this build was compiled with, as
    # frozen Strings, chosen when the gem was installed
    # (doc/contributors/design/cargo-features.md): empty for the default
    # build, or <tt>["preview-macos-un"]</tt> for one installed with
    # <tt>gem install ferro-notify-rust -- --features=preview-macos-un</tt>,
    # notify-rust's +UNUserNotificationCenter+ backend for macOS. A
    # feature builds code only on its own system, and is listed wherever
    # it was chosen. What a feature compiles is defined only in a build
    # with it, so +respond_to?+ and +defined?+ answer.
    #
    # === Example
    #
    #   Ferro::NotifyRust::FEATURES.include?("preview-macos-un") # => false, unless installed with it
    FEATURES = Native.features.map(&:-@).freeze
  end
end
