# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "ferro/notify_rust/ferro_notify_rust"
require_relative "close_reason"

module Ferro
  module NotifyRust
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: MIT OR Apache-2.0
    # SPDX-SnippetCopyrightText: 2017 Hendrik Sollich
    # SPDX-SnippetComment: NotificationResponse and its documentation from
    #   notify-rust 4.19.0 src/response.rs:47-102
    #++

    module NotificationResponse
      class Unit # :nodoc:
        include UnitVariant
        include NotificationResponse

        def initialize(name)
          @name = name
          freeze
        end

        private def to_native
          [@name]
        end
      end
      private_constant :Unit

      Default = Unit.new(:Default)

      class Action
        include TupleVariant
        include NotificationResponse

        def initialize(key)
          hold(Field.string(key))
        end

        private def to_native
          [:Action, (_ = @fields).first]
        end
      end

      class Reply
        include TupleVariant
        include NotificationResponse

        def initialize(text)
          hold(Field.string(text))
        end

        private def to_native
          [:Reply, (_ = @fields).first]
        end
      end

      class Closed
        include TupleVariant
        include NotificationResponse

        def initialize(reason)
          hold(Field.of(CloseReason, reason))
        end

        private def to_native
          [:Closed, CloseReason.__send__(:tag_of, (_ = @fields).first)]
        end
      end

      def self.from(key)
        from_native(Native.notification_response_from(NotifyRust.__send__(:string, key)))
      end

      def self.from_native(tag) # :nodoc:
        name, value = tag
        case name
        when :Default then Default
        when :Action then Action.new(String(value))
        when :Reply then Reply.new(String(value))
        else Closed.new(CloseReason.__send__(:from_native, value))
        end
      end
      private_class_method :from_native

      def is_default_action
        self == Default
      end

      def debug
        Native.notification_response_debug(__send__(:to_native))
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
