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

    # What became of a shown notification: the user clicked it, chose an
    # action, replied, or it closed.
    #
    # A notification with actions asks the user something, and the answer
    # comes back later. Matching strings such as <tt>"__closed"</tt>, as
    # NotificationHandle#wait_for_action passes, mixes the actions you
    # named with notify-rust's own keywords.
    #
    # NotificationHandle#wait_for_response yields one of these instead:
    # Default when the user activated the notification itself, Action
    # with the key of the button they chose, Reply with the text they
    # typed (only notify-rust's macOS backends produce it), or Closed with
    # a CloseReason.
    #
    # Each variant with data holds it by position, as Rust's pattern
    # <tt>NotificationResponse::Action(key)</tt> reaches it: +to_a+ gives
    # it, and <tt>in NotificationResponse::Action[key]</tt> matches it.
    #
    # Mirrors notify-rust's +NotificationResponse+
    # (<tt>src/response.rs:47-90</tt>).
    #
    # === Examples
    #
    #   handle.wait_for_response do |response|
    #     case response
    #     in Ferro::NotifyRust::NotificationResponse::Default then puts "body clicked"
    #     in Ferro::NotifyRust::NotificationResponse::Action[key] then puts "button '#{key}' clicked"
    #     in Ferro::NotifyRust::NotificationResponse::Reply[text] then puts "user replied: #{text}"
    #     in Ferro::NotifyRust::NotificationResponse::Closed[reason] then puts "closed: #{reason.debug}"
    #     end
    #   end
    module NotificationResponse
      # A response without data.
      class Unit # :nodoc:
        include UnitVariant
        include NotificationResponse

        # [name] Symbol, the notify-rust variant's name.
        def initialize(name)
          @name = name
          freeze
        end

        private def to_native
          [@name]
        end
      end
      private_constant :Unit

      # The default action was invoked: the user activated the
      # notification without choosing a specific button (clicked the body,
      # tapped the banner). It is the D-Bus <tt>"default"</tt> action key,
      # Apple's +UNNotificationDefaultActionIdentifier+, and a body click on
      # Windows.
      Default = Unit.new(:Default)

      # The user invoked a named action button.
      #
      # === Example
      #
      #   Ferro::NotifyRust::NotificationResponse::Action.new("reply")
      class Action
        include TupleVariant
        include NotificationResponse

        # Creates the variant from its field, by position.
        #
        # [key] String, the action's identifier: what you passed Notification#action first.
        def initialize(key)
          hold(Field.string(key))
        end

        private def to_native
          [:Action, (_ = @fields).first]
        end
      end

      # The user submitted an inline text reply. Only notify-rust's macOS
      # backends produce it; on other platforms it never comes.
      #
      # === Example
      #
      #   Ferro::NotifyRust::NotificationResponse::Reply.new("On my way")
      class Reply
        include TupleVariant
        include NotificationResponse

        # Creates the variant from its field, by position.
        #
        # [text] String, what the user typed.
        def initialize(text)
          hold(Field.string(text))
        end

        private def to_native
          [:Reply, (_ = @fields).first]
        end
      end

      # The notification closed without any action being taken.
      #
      # === Example
      #
      #   Ferro::NotifyRust::NotificationResponse::Closed.new(Ferro::NotifyRust::CloseReason::Dismissed)
      class Closed
        include TupleVariant
        include NotificationResponse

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

      # The response for the action key +key+: Action. Mirrors
      # <tt>From<&str> for NotificationResponse</tt>
      # (<tt>src/response.rs:92-102</tt>).
      #
      # [key] String, the action's identifier.
      #
      # === Example
      #
      #   Ferro::NotifyRust::NotificationResponse.from("ok").to_a # => ["ok"]
      def self.from(key)
        from_native(Native.notification_response_from(NotifyRust.__send__(:string, key)))
      end

      # The response the native layer's +tag+ names.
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

      # Whether this is Default, the user activating the notification
      # itself. Mirrors <tt>NotificationResponse::is_default_action</tt>
      # (<tt>src/response.rs:85-90</tt>).
      #
      # === Example
      #
      #   Ferro::NotifyRust::NotificationResponse::Default.is_default_action # => true
      def is_default_action
        self == Default
      end

      # notify-rust's derived +Debug+ text for this response
      # (<tt>src/response.rs:63</tt>), formatted by Rust. +inspect+ stays
      # Ruby's.
      #
      # === Example
      #
      #   Ferro::NotifyRust::NotificationResponse::Action.new("ok").debug # => "Action(\"ok\")"
      def debug
        Native.notification_response_debug(__send__(:to_native))
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
