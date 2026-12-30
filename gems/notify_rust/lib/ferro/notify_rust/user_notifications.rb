# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "ferro/notify_rust/ferro_notify_rust"
require_relative "error"
require_relative "internal/copy_value"
require_relative "internal/unit_variant"
require_relative "internal/identity"
require_relative "urgency"
require_relative "notification_id"
require_relative "builder"
require_relative "notification_handle"
require_relative "future"
require_relative "apple"

# notify-rust compiles these only for macOS with preview-macos-un
# (src/lib.rs:183-204, src/macos/mod.rs:23-41, src/error.rs:12-13).
return unless Ferro::NotifyRust.const_get(:PLATFORM) == :macos && Ferro::NotifyRust::FEATURES.include?("preview-macos-un")

module Ferro
  module NotifyRust
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: MIT OR Apache-2.0
    # SPDX-SnippetCopyrightText: 2017 Hendrik Sollich
    # SPDX-SnippetComment: the preview-macos-un API and its documentation,
    #   from notify-rust 4.19.1 src/macos/unusernotifications.rs,
    #   src/macos/mod.rs:23-41, src/notification.rs:256-268, :445-459,
    #   :502-512, :574-580, and mac-usernotifications 0.3.1 src/lib.rs,
    #   src/auth.rs, src/settings.rs, src/interrupt.rs, src/error.rs
    #++

    class InterruptionLevel
      include UnitVariant
      include CopyValue

      private_class_method :new

      def initialize(name) # :nodoc:
        @name = name
        freeze
      end

      def debug
        Native.interruption_level_debug(@name)
      end

      Passive = new(:Passive)

      Active = new(:Active)

      TimeSensitive = new(:TimeSensitive)

      Critical = new(:Critical)

      def self.from(urgency)
        unless urgency.is_a?(Urgency)
          raise TypeError, "no implicit conversion of #{urgency.class} into Ferro::NotifyRust::Urgency"
        end

        from_native(Native.interruption_level_from_urgency((_ = urgency).__send__(:to_native)))
      end

      def self.from_native(name) # :nodoc:
        { Passive: Passive, Active: Active, TimeSensitive: TimeSensitive, Critical: Critical }.fetch(name)
      end
      private_class_method :from_native

      private def to_native
        @name
      end
    end

    class AuthorizationStatus
      include UnitVariant
      include CopyValue

      private_class_method :new

      def initialize(name) # :nodoc:
        @name = name
        freeze
      end

      def debug
        Native.authorization_status_debug(@name)
      end

      NotDetermined = new(:NotDetermined)

      Denied = new(:Denied)

      Authorized = new(:Authorized)

      Provisional = new(:Provisional)

      Ephemeral = new(:Ephemeral)

      Unknown = new(:Unknown)

      def self.from_native(name) # :nodoc:
        const_get(name, false)
      end
      private_class_method :from_native

      private def to_native
        @name
      end
    end

    class NotificationSettingStatus
      include UnitVariant
      include CopyValue

      private_class_method :new

      def initialize(name) # :nodoc:
        @name = name
        freeze
      end

      def debug
        Native.notification_setting_status_debug(@name)
      end

      NotSupported = new(:NotSupported)

      Disabled = new(:Disabled)

      Enabled = new(:Enabled)

      Unknown = new(:Unknown)

      def self.from_native(name) # :nodoc:
        const_get(name, false)
      end
      private_class_method :from_native

      private def to_native
        @name
      end
    end

    class NotificationSettings < Data.define(:authorization_status, :alert_enabled, :badge_enabled,
      :sound_enabled, :lock_screen_enabled, :notification_center_enabled)
      include HashByIdentity

      def debug
        names = to_h.values.map do |status|
          unless status.is_a?(AuthorizationStatus) || status.is_a?(NotificationSettingStatus)
            raise TypeError, "no implicit conversion of #{status.class} into a notification status"
          end

          (_ = status).__send__(:to_native)
        end
        Native.notification_settings_debug(names)
      end

      def self.from_native(tag) # :nodoc:
        status, *settings = tag
        statuses = settings.map { |name| NotificationSettingStatus.__send__(:from_native, name) }
        new(AuthorizationStatus.__send__(:from_native, status), statuses.fetch(0), statuses.fetch(1),
          statuses.fetch(2), statuses.fetch(3), statuses.fetch(4))
      end
      private_class_method :from_native
    end

    class Error
      class MacUserNotifications < Error
      end
    end

    class MacOsError < StandardError
      def initialize(message = nil)
        super(message || Native.un_error_message(MacOsError.__send__(:variant_of, self)) || self.class.name)
      end

      def ==(other)
        other.instance_of?(self.class) && (_ = other).debug == debug
      end

      def debug
        @debug || Native.un_error_debug(MacOsError.__send__(:variant_of, self))
      end

      def self.variant_of(error) # :nodoc:
        variants = [self, *constants(false).map { |name| const_get(name, false) }]
        variant = error.class.ancestors.find { |ancestor| variants.include?(ancestor) } || self
        String(variant.name).split("::").last.to_sym
      end
      private_class_method :variant_of

      class NoBundleIdentifier < MacOsError
      end

      class NotificationRejected < MacOsError
      end

      class ResponseDeliveryInterupted < MacOsError
      end

      class MainThreadNotRunning < MacOsError
      end
    end

    def self.check_bundle
      Native.check_bundle
      nil
    end

    def self.request_auth_blocking
      Native.request_auth_blocking
    end

    def self.request_auth
      Future.__send__(:new) { Native.request_auth }
    end

    def self.get_notification_settings_blocking
      NotificationSettings.__send__(:from_native, Native.get_notification_settings_blocking)
    end

    def self.get_notification_settings
      Future.__send__(:new) do
        NotificationSettings.__send__(:from_native, Native.get_notification_settings)
      end
    end

    module Builder
      def interruption_level(level)
        unless level.is_a?(InterruptionLevel)
          raise TypeError, "no implicit conversion of #{level.class} into Ferro::NotifyRust::InterruptionLevel"
        end

        __send__(:native_interruption_level, (_ = level).__send__(:to_native))
        self
      end

      def urgency(urgency)
        kind = { Urgency => :Urgency, InterruptionLevel => :InterruptionLevel }.find { |type, _| urgency.is_a?(type) }&.last
        raise TypeError, "no implicit conversion of #{urgency.class} into Ferro::NotifyRust::InterruptionLevel" unless kind

        __send__(:native_urgency, kind, (_ = urgency).__send__(:to_native))
        self
      end

      def id(id)
        id = NotificationId.from(id) unless id.is_a?(NotificationId)
        __send__(:native_id, (_ = id).__send__(:to_native))
        self
      end

      def show_async
        copy = finalize
        Future.__send__(:new) { copy.__send__(:native_show_async) }
      end
    end

    class NotificationHandle
      include Builder
      include NsNotificationExt

      def id
        _, identifier = native_un_handle_id
        NotificationId::Mac.new(identifier)
      end

      def update
        native_update
        nil
      end

      def update_async
        Future.__send__(:new) { native_update_async }
      end

      def close
        native_close
        nil
      end

      def close_async
        Future.__send__(:new) { native_close_async }
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
