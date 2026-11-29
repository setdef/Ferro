# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "ferro/notify_rust/ferro_notify_rust"
require_relative "error"
require_relative "notification"
require_relative "notification_handle"
require_relative "urgency"

# notify-rust compiles these only for macOS without preview-macos-un
# (src/macos/mod.rs:5-14, src/error.rs:9-10, src/lib.rs:229-233).
return unless Ferro::NotifyRust.const_get(:PLATFORM) == :macos && !Ferro::NotifyRust::FEATURES.include?("preview-macos-un")

module Ferro
  module NotifyRust
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: MIT OR Apache-2.0
    # SPDX-SnippetCopyrightText: 2017 Hendrik Sollich
    # SPDX-SnippetComment: the deprecation of Urgency's export on macOS,
    #   from notify-rust 4.19.0 src/lib.rs:229-233
    #++

    # notify-rust deprecates Urgency's export on macOS: "Urgency is not
    # supported on macOS (NSUserNotificationCenter path)". The type stays
    # bound, since Hint::Urgency, which notify-rust does not deprecate,
    # holds one there (src/hints.rs:84-85); naming the constant warns as
    # the export does.
    deprecate_constant :Urgency

    #--
    # SPDX-SnippetEnd
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: MIT OR Apache-2.0
    # SPDX-SnippetCopyrightText: Felix Döring <development@felixdoering.com>, Hendrik Sollich <hendrik@hoodie.de>
    # SPDX-SnippetComment: mac-notification-sys 0.6.15's errors, their
    #   documentation and Display text, src/error.rs:9-101, and its
    #   application functions, src/lib.rs:119-158
    #++

    # mac-notification-sys's error, which notify-rust re-exports as
    # <tt>error::MacOsError</tt> and NotifyRust.set_application raises.
    # A build with notify-rust's +preview-macos-un+ feature has
    # mac-usernotifications's error under this name instead, as
    # notify-rust re-exports that one there.
    #
    # It is one of two variants: Application, for setting the application
    # notifications come from, holding an ApplicationError, and
    # Notification, for delivering or scheduling one, holding a
    # NotificationError. The error a variant holds is its one field, by
    # position, as Rust's pattern <tt>MacOsError::Application(error)</tt>
    # reaches it: +to_a+ gives it, and
    # <tt>in MacOsError::Application[ApplicationError::AlreadySet[name]]</tt>
    # matches it. The message is that error's. This tree is
    # mac-notification-sys's, apart from notify-rust's Error, as
    # notify-rust keeps the two types apart. #debug answers the +Debug+
    # text Rust formats; +inspect+ stays Ruby's. Defined only on macOS, without +preview-macos-un+.
    #
    # Mirrors mac-notification-sys's +Error+ (mac-notification-sys
    # <tt>src/error.rs:69-101</tt>).
    #
    # === Example
    #
    #   begin
    #     Ferro::NotifyRust.set_application("com.apple.Safari")
    #   rescue Ferro::NotifyRust::MacOsError::Application => e
    #     e => Ferro::NotifyRust::MacOsError::Application[Ferro::NotifyRust::ApplicationError::AlreadySet[name]]
    #     warn "#{name} was set first"
    #   end
    class MacOsError < StandardError
      # The error the variant holds, its one field, for Ruby's array
      # patterns.
      def deconstruct
        [@error]
      end

      # The error the variant holds, as #deconstruct gives it.
      def to_a
        deconstruct
      end

      # mac-notification-sys's derived +Debug+ text for this error,
      # formatted by Rust, such as
      # <tt>Application(AlreadySet("com.apple.Safari"))</tt>.
      #
      # === Example
      #
      #   Ferro::NotifyRust::MacOsError::Notification.new(Ferro::NotifyRust::NotificationError::UnableToDeliver.new).debug
      #   # => "Notification(UnableToDeliver)"
      def debug
        outer, leaf, name = MacOsError.__send__(:tag_of, self)
        Native.mac_os_error_debug(outer, leaf, name)
      end

      # The error for the native layer's tag: the variant's name, the
      # inner error's, and the bundle identifier an ApplicationError holds.
      def self.from_native(outer, leaf, name) # :nodoc:
        if outer == :Application
          Application.new(ApplicationError.const_get(leaf, false).new(name.to_s))
        else
          Notification.new(NotificationError.const_get(leaf, false).new)
        end
      end
      private_class_method :from_native

      # The native layer's tag for +error+, a MacOsError, an
      # ApplicationError, or a NotificationError: the variant's name, or
      # +nil+ for an inner error alone, the inner error's name, and its
      # bundle identifier, or +nil+.
      def self.tag_of(error) # :nodoc:
        inner = error.is_a?(MacOsError) ? (_ = error).to_a.first : error
        outer = (error.class.name || "").split("::").last.to_sym if error.is_a?(MacOsError)
        leaf = (inner.class.name || "").split("::").last.to_sym
        [outer, leaf, inner.is_a?(ApplicationError) ? (_ = inner).to_a.first : nil]
      end
      private_class_method :tag_of

      # Setting the application that sends notifications failed.
      #
      # === Example
      #
      #   Ferro::NotifyRust::MacOsError::Application.new(Ferro::NotifyRust::ApplicationError::CouldNotSet.new("a.b")).message
      #   # => "Could not set application 'a.b', using default \"com.apple.Terminal\""
      class Application < MacOsError
        # Creates the variant around +error+.
        #
        # [error] ApplicationError; anything else raises +TypeError+.
        def initialize(error)
          @error = Field.of(ApplicationError, error)
          super(error.message)
        end
      end

      # Delivering or scheduling a notification failed.
      #
      # === Example
      #
      #   Ferro::NotifyRust::MacOsError::Notification.new(Ferro::NotifyRust::NotificationError::ScheduleInThePast.new).message
      #   # => "Can not schedule notification in the past"
      class Notification < MacOsError
        # Creates the variant around +error+.
        #
        # [error] NotificationError; anything else raises +TypeError+.
        def initialize(error)
          @error = Field.of(NotificationError, error)
          super(error.message)
        end
      end
    end

    # Setting the application that sends notifications failed, as
    # mac-notification-sys's +ApplicationError+, which notify-rust
    # re-exports, reports it. Each kind is a subclass with
    # mac-notification-sys's message, and holds the bundle identifier by
    # position, as Rust's <tt>AlreadySet(name)</tt> does: +to_a+ gives it.
    # MacOsError::Application holds one. Defined only on macOS, without +preview-macos-un+.
    #
    # Mirrors mac-notification-sys's +ApplicationError+
    # (<tt>src/error.rs:9-36</tt>).
    #
    # === Example
    #
    #   Ferro::NotifyRust::ApplicationError::AlreadySet.new("a.b").to_a # => ["a.b"]
    class ApplicationError < StandardError
      # Creates the error for the bundle identifier +name+, with
      # mac-notification-sys's message. This class itself, which is no
      # variant, takes +name+ as its message.
      #
      # [name] String, the bundle identifier.
      def initialize(name = "")
        @name = Field.string(name)
        super(text)
      end

      # The message for the bundle identifier the error holds.
      private def text
        @name
      end

      # The bundle identifier, the variant's one field, for Ruby's array
      # patterns.
      def deconstruct
        [@name]
      end

      # The bundle identifier, as #deconstruct gives it.
      def to_a
        deconstruct
      end

      # mac-notification-sys's derived +Debug+ text for this error,
      # formatted by Rust.
      #
      # === Example
      #
      #   Ferro::NotifyRust::ApplicationError::AlreadySet.new("a.b").debug # => "AlreadySet(\"a.b\")"
      def debug
        outer, leaf, name = MacOsError.__send__(:tag_of, self)
        Native.mac_os_error_debug(outer, leaf, name)
      end

      # The application was already set: it can be set only once per
      # process, and sending a notification first sets the default.
      #
      # === Example
      #
      #   Ferro::NotifyRust::ApplicationError::AlreadySet.new("a.b").message
      #   # => "Application 'a.b' can only be set once."
      class AlreadySet < ApplicationError
        private def text
          "Application '#{@name}' can only be set once."
        end
      end

      # No application has that bundle identifier. notify-rust then
      # sends as Terminal.
      #
      # === Example
      #
      #   Ferro::NotifyRust::ApplicationError::CouldNotSet.new("a.b").message
      #   # => "Could not set application 'a.b', using default \"com.apple.Terminal\""
      class CouldNotSet < ApplicationError
        private def text
          "Could not set application '#{@name}', using default \"com.apple.Terminal\""
        end
      end
    end

    # Delivering or scheduling a notification failed, as
    # mac-notification-sys's +NotificationError+, which notify-rust
    # re-exports, reports it. Each kind is a subclass with
    # mac-notification-sys's message. MacOsError::Notification holds one.
    # Defined only on macOS, without +preview-macos-un+.
    #
    # Mirrors mac-notification-sys's +NotificationError+
    # (<tt>src/error.rs:38-66</tt>).
    #
    # === Example
    #
    #   Ferro::NotifyRust::NotificationError::UnableToDeliver.new.message # => "Could not deliver notification"
    class NotificationError < StandardError
      # Creates the error. Without a +message+, or with +nil+, the message
      # is mac-notification-sys's.
      #
      # [message] String, the error message.
      def initialize(message = nil)
        super(message || text)
      end

      # mac-notification-sys's derived +Debug+ text for this error,
      # formatted by Rust.
      #
      # === Example
      #
      #   Ferro::NotifyRust::NotificationError::ScheduleInThePast.new.debug # => "ScheduleInThePast"
      def debug
        outer, leaf, name = MacOsError.__send__(:tag_of, self)
        Native.mac_os_error_debug(outer, leaf, name)
      end

      # The message mac-notification-sys gives this kind; Ruby's default,
      # the class name, for this class itself, which is no variant.
      private def text
        nil
      end

      # A notification cannot be scheduled in the past.
      #
      # === Example
      #
      #   raise Ferro::NotifyRust::NotificationError::ScheduleInThePast
      class ScheduleInThePast < NotificationError
        private def text
          "Can not schedule notification in the past"
        end
      end

      # Scheduling the notification failed.
      #
      # === Example
      #
      #   raise Ferro::NotifyRust::NotificationError::UnableToSchedule
      class UnableToSchedule < NotificationError
        private def text
          "Could not schedule notification"
        end
      end

      # Delivering the notification failed.
      #
      # === Example
      #
      #   raise Ferro::NotifyRust::NotificationError::UnableToDeliver
      class UnableToDeliver < NotificationError
        private def text
          "Could not deliver notification"
        end
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
