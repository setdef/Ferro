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

    class MacOsError < StandardError
      def deconstruct
        [@error]
      end

      def to_a
        deconstruct
      end

      def debug
        outer, leaf, name = MacOsError.__send__(:tag_of, self)
        Native.mac_os_error_debug(outer, leaf, name)
      end

      def self.from_native(outer, leaf, name) # :nodoc:
        if outer == :Application
          Application.new(ApplicationError.const_get(leaf, false).new(name.to_s))
        else
          Notification.new(NotificationError.const_get(leaf, false).new)
        end
      end
      private_class_method :from_native

      def self.tag_of(error) # :nodoc:
        inner = error.is_a?(MacOsError) ? (_ = error).to_a.first : error
        outer = variant_name(error.class, MacOsError) if error.is_a?(MacOsError)
        leaf = variant_name(inner.class, inner.is_a?(ApplicationError) ? ApplicationError : NotificationError)
        [outer, leaf, inner.is_a?(ApplicationError) ? (_ = inner).to_a.first : nil]
      end
      private_class_method :tag_of

      def self.variant_name(klass, root) # :nodoc:
        return String(klass.name).split("::").last.to_sym unless klass <= root

        variants = root.constants(false).map { |name| root.const_get(name, false) }
        variant = klass.ancestors.find { |ancestor| ancestor.equal?(root) || variants.include?(ancestor) } || root
        String(variant.name).split("::").last.to_sym
      end
      private_class_method :variant_name

      class Application < MacOsError
        def initialize(error)
          @error = Field.of(ApplicationError, error)
          super(error.message)
        end
      end

      class Notification < MacOsError
        def initialize(error)
          @error = Field.of(NotificationError, error)
          super(error.message)
        end
      end
    end

    class ApplicationError < StandardError
      def initialize(name = "")
        @name = Field.string(name)
        super(text)
      end

      private def text
        @name
      end

      def deconstruct
        [@name]
      end

      def to_a
        deconstruct
      end

      def debug
        outer, leaf, name = MacOsError.__send__(:tag_of, self)
        Native.mac_os_error_debug(outer, leaf, name)
      end

      class AlreadySet < ApplicationError
        private def text
          "Application '#{@name}' can only be set once."
        end
      end

      class CouldNotSet < ApplicationError
        private def text
          "Could not set application '#{@name}', using default \"com.apple.Terminal\""
        end
      end
    end

    class NotificationError < StandardError
      def initialize(message = nil)
        super(message || text)
      end

      def debug
        outer, leaf, name = MacOsError.__send__(:tag_of, self)
        Native.mac_os_error_debug(outer, leaf, name)
      end

      private def text
        nil
      end

      class ScheduleInThePast < NotificationError
        private def text
          "Can not schedule notification in the past"
        end
      end

      class UnableToSchedule < NotificationError
        private def text
          "Could not schedule notification"
        end
      end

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
