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

# notify-rust compiles these only for macOS (src/macos/mod.rs,
# src/notification.rs:521-537, src/error.rs:9-10).
return unless Ferro::NotifyRust.const_get(:PLATFORM) == :macos

module Ferro
  module NotifyRust
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: MIT OR Apache-2.0
    # SPDX-SnippetCopyrightText: Felix Döring <development@felixdoering.com>, Hendrik Sollich <hendrik@hoodie.de>
    # SPDX-SnippetComment: mac-notification-sys 0.6.15's errors, their
    #   documentation and Display text, src/error.rs:9-101, and its
    #   application functions, src/lib.rs:119-158
    #++

    class Error
      class MacNotificationSys < Error
      end
    end

    def self.set_application(bundle_ident)
      bundle_ident = NotifyRust.__send__(:string, bundle_ident)
      return deprecated_set_application(bundle_ident) if FEATURES.include?("preview-macos-un")

      failure = Native.set_application(bundle_ident)
      if failure
        outer, leaf, name = failure
        raise MacOsError.__send__(:from_native, outer, leaf, name)
      end

      nil
    end

    def self.deprecated_set_application(bundle_ident) # :nodoc:
      warn "these functions have no effect in this configuration", category: :deprecated, uplevel: 2
      failure = Native.un_set_application(bundle_ident)
      if failure
        message, debug = failure
        error = Error::MacNotificationSys.new(message)
        error.instance_variable_set(:@debug, debug)
        raise error
      end

      nil
    end
    private_class_method :deprecated_set_application

    def self.get_bundle_identifier_or_default(app_name)
      if FEATURES.include?("preview-macos-un")
        warn "these functions have no effect in this configuration", category: :deprecated, uplevel: 1
      end
      Native.get_bundle_identifier_or_default(NotifyRust.__send__(:string, app_name))
    end

    #--
    # SPDX-SnippetEnd
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: MIT OR Apache-2.0
    # SPDX-SnippetCopyrightText: 2017 Hendrik Sollich
    # SPDX-SnippetComment: scheduling from notify-rust 4.19.0
    #   src/notification.rs:521-537 and src/macos/nsusernotifications.rs:275-291
    #++

    class NotificationHandle
      def self.new(notification)
        unless notification.is_a?(Notification)
          raise TypeError, "no implicit conversion of #{notification.nil? ? 'nil' : notification.class} into Ferro::NotifyRust::Notification"
        end

        handle = Native.notification_handle_new(self, notification)
        return scope(handle, :new) unless block_given?

        scope(handle, :new) { |held| yield held }
      end
    end

    module Builder
      def schedule(time)
        raise TypeError, "no implicit conversion of #{time.class} into Time" unless time.is_a?(::Time)

        __send__(:native_schedule, time.to_i)
      end

      def schedule_raw(timestamp)
        __send__(:native_schedule_raw, timestamp)
      end
    end

    #--
    # SPDX-SnippetEnd
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: MIT OR Apache-2.0
    # SPDX-SnippetCopyrightText: 2017 Hendrik Sollich
    # SPDX-SnippetComment: Notification::reply and NsNotificationExt, and
    #   their documentation, from notify-rust 4.19.0
    #   src/notification.rs:239-254 and src/macos/ns_ext.rs:1-43
    #++

    module Builder
      def reply(placeholder)
        __send__(:native_reply, placeholder)
        self
      end
    end

    module NsNotificationExt
      def close_button(label)
        __send__(:native_close_button, label)
        self
      end

      def actions_label(label)
        __send__(:native_actions_label, label)
        self
      end
    end

    class Notification
      include NsNotificationExt
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
