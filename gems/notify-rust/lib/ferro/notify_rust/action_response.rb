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
    # SPDX-SnippetComment: ActionResponse and its documentation from
    #   notify-rust 4.19.0 src/response.rs:104-122
    #++

    # The answer to a notification, as notify-rust's older API reports it.
    #
    # Deprecated since notify-rust 4.18.0: use NotificationResponse, which
    # covers more cases. notify-rust keeps this type so existing code still
    # compiles, and NotifyRust.handle_action (Linux) still yields it.
    #
    # Custom carries the key of the action the user chose, or
    # <tt>"default"</tt> when they clicked the notification itself; Closed
    # carries a CloseReason.
    #
    # Each variant holds its field by position, as Rust's pattern
    # <tt>ActionResponse::Custom(key)</tt> reaches it: +to_a+ gives it.
    # notify-rust derives no +PartialEq+ for this type, so the variants'
    # comparison by value is Ruby's, as for any Ruby value object.
    #
    # Mirrors notify-rust's +ActionResponse+ (<tt>src/response.rs:104-116</tt>).
    #
    # === Example
    #
    #   Ferro::NotifyRust.handle_action(id) do |response|
    #     case response
    #     in Ferro::NotifyRust::ActionResponse::Custom[key] then puts "chose #{key}"
    #     in Ferro::NotifyRust::ActionResponse::Closed[reason] then puts "closed: #{reason.debug}"
    #     end
    #   end
    module ActionResponse
      # The user clicked a named action button, or the notification body,
      # whose key is <tt>"default"</tt>.
      #
      # === Example
      #
      #   Ferro::NotifyRust::ActionResponse::Custom.new("default")
      class Custom
        include TupleVariant
        include ActionResponse

        # Creates the variant from its field, by position.
        #
        # [key] String, the action's identifier.
        def initialize(key)
          hold(Field.string(key))
        end

        private def to_native
          [:Custom, (_ = @fields).first]
        end
      end

      # The notification closed without any action being taken.
      #
      # === Example
      #
      #   Ferro::NotifyRust::ActionResponse::Closed.new(Ferro::NotifyRust::CloseReason::Expired)
      class Closed
        include TupleVariant
        include ActionResponse

        # Creates the variant from its field, by position.
        #
        # [reason] CloseReason, why it closed.
        def initialize(reason)
          hold(Field.of(CloseReason, reason))
        end

        private def to_native
          [:Closed, CloseReason.__send__(:tag_of, (_ = @fields).first)]
        end
      end

      # The response for the action key +key+: Custom. Mirrors
      # <tt>From<&str> for ActionResponse</tt>
      # (<tt>src/response.rs:118-122</tt>).
      #
      # [key] String, the action's identifier.
      #
      # === Example
      #
      #   Ferro::NotifyRust::ActionResponse.from("ok").to_a # => ["ok"]
      def self.from(key)
        from_native(Native.action_response_from(NotifyRust.__send__(:string, key)))
      end

      # The response the native layer's +tag+ names.
      def self.from_native(tag) # :nodoc:
        name, value = tag
        (name == :Custom) ? Custom.new(String(value)) : Closed.new(CloseReason.__send__(:from_native, value))
      end
      private_class_method :from_native

      # notify-rust's derived +Debug+ text for this response
      # (<tt>src/response.rs:110</tt>), formatted by Rust. +inspect+ stays
      # Ruby's.
      #
      # === Example
      #
      #   Ferro::NotifyRust::ActionResponse::Custom.new("ok").debug # => "Custom(\"ok\")"
      def debug
        Native.action_response_debug(__send__(:to_native))
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
