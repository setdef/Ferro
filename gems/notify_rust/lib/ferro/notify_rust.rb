# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require_relative "notify_rust/version"
require "ferro/notify_rust/ferro_notify_rust"
require_relative "notify_rust/features"
require_relative "notify_rust/error"
require_relative "notify_rust/internal/tuple_variant"
require_relative "notify_rust/internal/copy_value"
require_relative "notify_rust/internal/identity"
require_relative "notify_rust/internal/ordering"
require_relative "notify_rust/internal/data_members"
require_relative "notify_rust/internal/unit_variant"
require_relative "notify_rust/urgency"
require_relative "notify_rust/timeout"
require_relative "notify_rust/close_reason"
require_relative "notify_rust/notification_response"
require_relative "notify_rust/action_response"
require_relative "notify_rust/notification_id"
require_relative "notify_rust/hint"
require_relative "notify_rust/server_information"
require_relative "notify_rust/builder"
require_relative "notify_rust/notification"
require_relative "notify_rust/notification_handle"
require_relative "notify_rust/future"
require_relative "notify_rust/linux"
require_relative "notify_rust/zbus"
require_relative "notify_rust/linux_windows"
require_relative "notify_rust/windows"
require_relative "notify_rust/apple"
require_relative "notify_rust/apple_ns"
require_relative "notify_rust/user_notifications"

module Ferro
  #--
  # SPDX-SnippetBegin
  # SPDX-License-Identifier: MIT OR Apache-2.0
  # SPDX-SnippetCopyrightText: 2017 Hendrik Sollich
  # SPDX-SnippetComment: the crate overview from notify-rust 4.19.0
  #   src/lib.rs:1-141
  #++

  module NotifyRust
    private_constant :PLATFORM, :Native

    def self.string(value) # :nodoc:
      string = String.try_convert(value)
      raise TypeError, "no implicit conversion of #{value.nil? ? 'nil' : value.class} into String" unless string

      -string
    end
    private_class_method :string
  end

  #--
  # SPDX-SnippetEnd
  #++
end

module Ferro
  module NotifyRust
    DataMembers.resolve
    private_constant :DataMembers
  end
end
