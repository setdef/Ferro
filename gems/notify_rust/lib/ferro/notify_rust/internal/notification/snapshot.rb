# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

module Ferro
  module NotifyRust
    class Notification
      class Snapshot # :nodoc:
        def initialize(notification)
          @notification = notification
          freeze
        end

        attr_reader :notification

        def marshal_dump
          raise TypeError, "no _dump_data is defined for class Ferro::NotifyRust::Notification"
        end
      end
      private_constant :Snapshot
    end
  end
end
