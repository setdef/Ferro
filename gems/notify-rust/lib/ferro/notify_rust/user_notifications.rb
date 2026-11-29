# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "ferro/notify_rust/ferro_notify_rust"
require_relative "error"
require_relative "copy_value"
require_relative "unit_variant"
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
    #   from notify-rust 4.19.0 src/macos/unusernotifications.rs,
    #   src/macos/mod.rs:23-41, src/notification.rs:256-268, :445-459,
    #   :502-512, :574-580, and mac-usernotifications 0.3.1 src/lib.rs,
    #   src/auth.rs, src/settings.rs, src/interrupt.rs, src/error.rs
    #++

    # How a notification interrupts the user, macOS's
    # +UNNotificationInterruptionLevel+, which macOS reads from macOS 12 on
    # and ignores on older systems.
    #
    # Focus modes and Do Not Disturb decide whether a notification lights
    # the screen or plays its sound. A notification's level says how hard
    # it may push through them: Passive waits in the list, Active (the
    # default) presents at once, TimeSensitive breaks through Focus, and
    # Critical breaks through mute and Do Not Disturb as well, which macOS
    # allows only an application with Apple's special entitlement.
    #
    # Builder#interruption_level sets it, and Builder#urgency maps an
    # Urgency to one. Each is a frozen constant, as Rust's +Copy+ enum
    # values are, compared by variant, and +dup+ and +clone+ answer the
    # value itself. #debug answers its +Debug+ text.
    # Defined only on macOS, in a build with notify-rust's
    # +preview-macos-un+ feature. Mirrors mac-usernotifications's
    # +InterruptionLevel+, which notify-rust re-exports
    # (<tt>src/lib.rs:183-184</tt>; mac-usernotifications
    # <tt>src/interrupt.rs:3-20</tt>).
    #
    # === Example
    #
    #   Ferro::NotifyRust::Notification.new.summary("Build failed")
    #     .interruption_level(Ferro::NotifyRust::InterruptionLevel::TimeSensitive)
    class InterruptionLevel
      include UnitVariant
      include CopyValue

      private_class_method :new

      # The variant named +name+.
      #
      # [name] Symbol.
      def initialize(name)
        @name = name
        freeze
      end

      # The variant's +Debug+ text, such as <tt>"TimeSensitive"</tt>.
      def debug
        Native.interruption_level_debug(@name)
      end

      # Adds the notification to the list without lighting the screen or
      # playing a sound.
      Passive = new(:Passive)

      # Presents the notification at once, lights the screen, and can play
      # a sound. The default.
      Active = new(:Active)

      # Presents the notification at once and breaks through Focus.
      TimeSensitive = new(:TimeSensitive)

      # Presents the notification at once and breaks through mute and Do
      # Not Disturb. macOS requires a special entitlement for it.
      Critical = new(:Critical)

      # The variant a native tag names.
      def self.from_native(name) # :nodoc:
        { Passive: Passive, Active: Active, TimeSensitive: TimeSensitive, Critical: Critical }.fetch(name)
      end
      private_class_method :from_native

      private def to_native
        @name
      end
    end

    # Whether the application may post notifications, as the user decided
    # in System Settings or when NotifyRust.request_auth asked.
    #
    # NotDetermined until the user has been asked, then Denied or
    # Authorized; Provisional for quiet delivery without asking, Ephemeral
    # for an App Clip, and Unknown for a status macOS adds later. Each is
    # a frozen constant, compared by variant, whose +dup+ and +clone+
    # answer itself. Defined only on macOS, in a
    # build with +preview-macos-un+. Mirrors mac-usernotifications's
    # +AuthorizationStatus+ (mac-usernotifications
    # <tt>src/settings.rs:5-38</tt>), which notify-rust's settings return.
    #
    # === Example
    #
    #   settings = Ferro::NotifyRust.get_notification_settings_blocking
    #   settings.authorization_status == Ferro::NotifyRust::AuthorizationStatus::Authorized
    class AuthorizationStatus
      include UnitVariant
      include CopyValue

      private_class_method :new

      # The variant named +name+.
      #
      # [name] Symbol.
      def initialize(name)
        @name = name
        freeze
      end

      # The variant's +Debug+ text, such as <tt>"Denied"</tt>.
      def debug
        Native.authorization_status_debug(@name)
      end

      # The user has not been asked yet.
      NotDetermined = new(:NotDetermined)

      # The user turned notifications off.
      Denied = new(:Denied)

      # The user allowed notifications.
      Authorized = new(:Authorized)

      # Notifications arrive quietly, without the user having been asked.
      Provisional = new(:Provisional)

      # An App Clip's short-lived permission.
      Ephemeral = new(:Ephemeral)

      # A status macOS reported that mac-usernotifications does not know.
      Unknown = new(:Unknown)

      # The variant a native tag names.
      def self.from_native(name) # :nodoc:
        const_get(name, false)
      end
      private_class_method :from_native

      private def to_native
        @name
      end
    end

    # Whether one way of showing notifications is on: banners, badges,
    # sounds, the lock screen, or Notification Center.
    #
    # Each is a frozen constant, compared by variant, whose +dup+ and
    # +clone+ answer itself. Defined only on macOS, in a build with +preview-macos-un+. Mirrors
    # mac-usernotifications's +NotificationSettingStatus+
    # (mac-usernotifications <tt>src/settings.rs:40-62</tt>).
    #
    # === Example
    #
    #   Ferro::NotifyRust.get_notification_settings_blocking.sound_enabled
    #   # => Ferro::NotifyRust::NotificationSettingStatus::Enabled
    class NotificationSettingStatus
      include UnitVariant
      include CopyValue

      private_class_method :new

      # The variant named +name+.
      #
      # [name] Symbol.
      def initialize(name)
        @name = name
        freeze
      end

      # The variant's +Debug+ text, such as <tt>"Enabled"</tt>.
      def debug
        Native.notification_setting_status_debug(@name)
      end

      # This Mac or macOS version has no such setting.
      NotSupported = new(:NotSupported)

      # The setting is off.
      Disabled = new(:Disabled)

      # The setting is on.
      Enabled = new(:Enabled)

      # A value macOS reported that mac-usernotifications does not know.
      Unknown = new(:Unknown)

      # The variant a native tag names.
      def self.from_native(name) # :nodoc:
        const_get(name, false)
      end
      private_class_method :from_native

      private def to_native
        @name
      end
    end

    # The application's notification settings, as macOS reports them
    # without asking the user anything.
    #
    # Read them with NotifyRust.get_notification_settings_blocking, or
    # NotifyRust.get_notification_settings. A value with six public
    # fields, as Rust's struct is: +authorization_status+, an
    # AuthorizationStatus, and +alert_enabled+, +badge_enabled+,
    # +sound_enabled+, +lock_screen_enabled+, and
    # +notification_center_enabled+, each a NotificationSettingStatus.
    # #debug answers its +Debug+ text. Defined only on macOS, in a build
    # with +preview-macos-un+. Mirrors mac-usernotifications's
    # +NotificationSettings+ (mac-usernotifications
    # <tt>src/settings.rs:64-84</tt>).
    #
    # === Example
    #
    #   settings = Ferro::NotifyRust.get_notification_settings_blocking
    #   settings.alert_enabled # => Ferro::NotifyRust::NotificationSettingStatus::Enabled
    class NotificationSettings < Data.define(:authorization_status, :alert_enabled, :badge_enabled,
      :sound_enabled, :lock_screen_enabled, :notification_center_enabled)
      # The derived +Debug+ text, formatted by Rust, such as
      # <tt>NotificationSettings { authorization_status: Denied, ... }</tt>.
      # Raises +TypeError+ for a field that holds no status of its kind,
      # which Rust's type checker would refuse.
      def debug
        names = to_h.values.map do |status|
          unless status.is_a?(AuthorizationStatus) || status.is_a?(NotificationSettingStatus)
            raise TypeError, "no implicit conversion of #{status.class} into a notification status"
          end

          (_ = status).__send__(:to_native)
        end
        Native.notification_settings_debug(names)
      end

      # The settings a native tag holds: the six fields' variant names.
      def self.from_native(tag) # :nodoc:
        status, *settings = tag
        statuses = settings.map { |name| NotificationSettingStatus.__send__(:from_native, name) }
        new(AuthorizationStatus.__send__(:from_native, status), statuses.fetch(0), statuses.fetch(1),
          statuses.fetch(2), statuses.fetch(3), statuses.fetch(4))
      end
      private_class_method :from_native
    end

    class Error
      # macOS's +UNUserNotificationCenter+ refused: notify-rust's error
      # around mac-usernotifications's, a MacOsError, which notify-rust
      # keeps in a private field; the message is its text, and #debug
      # shows it. Builder#show, NotificationHandle#update, and the waits
      # raise it. Defined only on macOS, in a build with
      # +preview-macos-un+.
      #
      # === Example
      #
      #   begin
      #     Ferro::NotifyRust::Notification.new.summary("Hi").show
      #   rescue Ferro::NotifyRust::Error::MacUserNotifications => e
      #     e.message # => "No bundle identifier found. UNUserNotificationCenter requires a valid .app bundle."
      #   end
      class MacUserNotifications < Error
      end
    end

    # mac-usernotifications's error, which notify-rust re-exports as
    # <tt>error::MacOsError</tt> in a build with +preview-macos-un+, and
    # which NotifyRust.check_bundle, NotifyRust.request_auth_blocking, and
    # NotifyRust.get_notification_settings_blocking raise.
    #
    # Each kind is a subclass named for its variant, with
    # mac-usernotifications's message: NoBundleIdentifier, for a process
    # that is not part of an application bundle; NotificationRejected,
    # when macOS refuses a request; ResponseDeliveryInterupted (the
    # crate's spelling), when the answer was lost on its way; and
    # MainThreadNotRunning, for a wait while the main thread runs no run
    # loop. The enum is non-exhaustive, so a variant a later release adds
    # raises this class itself. None holds a field: the one
    # ResponseDeliveryInterupted holds, futures-channel's +Canceled+, has
    # no data. #debug answers the +Debug+ text Rust formats; +inspect+
    # stays Ruby's. Defined only on macOS, in a build with
    # +preview-macos-un+. Mirrors mac-usernotifications's +Error+
    # (mac-usernotifications <tt>src/error.rs:1-20</tt>).
    #
    # === Example
    #
    #   begin
    #     Ferro::NotifyRust.check_bundle
    #   rescue Ferro::NotifyRust::MacOsError::NoBundleIdentifier => e
    #     warn e.message
    #   end
    class MacOsError < StandardError
      # Without +message+, mac-usernotifications's text for the variant;
      # the base class takes the message it is given.
      #
      # [message] String.
      def initialize(message = nil)
        super(message || Native.un_error_message(MacOsError.__send__(:variant_of, self)) || self.class.name)
      end

      # mac-usernotifications's derived +Debug+ text for this error, such
      # as <tt>"NoBundleIdentifier"</tt>, formatted by Rust; +nil+ for the
      # base class, which stands for no variant.
      def debug
        @debug || Native.un_error_debug(MacOsError.__send__(:variant_of, self))
      end

      # The variant's name for +error+'s class.
      def self.variant_of(error) # :nodoc:
        (error.class.name || "").split("::").last.to_sym
      end
      private_class_method :variant_of

      # The process is not part of an application bundle with a bundle
      # identifier, which +UNUserNotificationCenter+ needs.
      #
      # === Example
      #
      #   raise Ferro::NotifyRust::MacOsError::NoBundleIdentifier
      class NoBundleIdentifier < MacOsError
      end

      # macOS refused the notification request, or the answer a request
      # waited for.
      #
      # === Example
      #
      #   raise Ferro::NotifyRust::MacOsError::NotificationRejected
      class NotificationRejected < MacOsError
      end

      # The answer was lost before it arrived.
      #
      # === Example
      #
      #   raise Ferro::NotifyRust::MacOsError::ResponseDeliveryInterupted
      class ResponseDeliveryInterupted < MacOsError
      end

      # A wait for the user's answer, away from the main thread, while the
      # main thread runs no run loop.
      #
      # === Example
      #
      #   raise Ferro::NotifyRust::MacOsError::MainThreadNotRunning
      class MainThreadNotRunning < MacOsError
      end
    end

    # Checks that the process is part of an application bundle with a
    # bundle identifier, which +UNUserNotificationCenter+ needs: returns
    # +nil+, or raises MacOsError::NoBundleIdentifier. A Ruby started as
    # +ruby+ is not; see the gem's README for a bundle that wraps one.
    # Defined only on macOS, in a build with +preview-macos-un+. Mirrors
    # notify-rust's re-export of +check_bundle+
    # (<tt>src/macos/mod.rs:41</tt>; mac-usernotifications
    # <tt>src/lib.rs:236-244</tt>).
    #
    # After NotifyRust.set_application, in a process with no bundle, this
    # answers what notify-rust answers, +nil+, since set_application makes
    # macOS report another application's identifier; every call that
    # would then reach the notification center raises NoBundleIdentifier,
    # since the center would abort the process.
    #
    # === Example
    #
    #   Ferro::NotifyRust.check_bundle # raises MacOsError::NoBundleIdentifier outside a bundle
    def self.check_bundle
      Native.check_bundle
      nil
    end

    # Asks the user to allow alerts and sounds, as macOS asks once per
    # application, and returns +true+ if they did, +false+ if not. Once
    # the user has answered, macOS answers at once without asking again.
    # Raises MacOsError (NoBundleIdentifier outside a bundle). It waits
    # with Ruby's global VM lock released, and nothing can end the wait
    # early. Defined only on macOS, in a build with +preview-macos-un+.
    # Mirrors notify-rust's re-export of <tt>blocking::request_auth</tt>
    # (<tt>src/macos/mod.rs:35-39</tt>; mac-usernotifications
    # <tt>src/auth.rs:58-69</tt>).
    #
    # === Example
    #
    #   warn "notifications are off" unless Ferro::NotifyRust.request_auth_blocking
    def self.request_auth_blocking
      Native.request_auth_blocking
    end

    # As NotifyRust.request_auth_blocking, as a Future, whose +value+
    # asks and waits, and which an interrupt (Ctrl-C,
    # <tt>Thread#raise</tt>, +Timeout+) ends. Defined only on macOS, in a
    # build with +preview-macos-un+. Mirrors notify-rust's re-export of
    # +request_auth+ (<tt>src/macos/mod.rs:41</tt>;
    # mac-usernotifications <tt>src/auth.rs:49-56</tt>).
    #
    # === Example
    #
    #   granted = Ferro::NotifyRust.request_auth.value
    def self.request_auth
      Future.__send__(:new) { Native.request_auth }
    end

    # The application's NotificationSettings, without asking the user
    # anything. Raises MacOsError (NoBundleIdentifier outside a bundle).
    # It waits with Ruby's global VM lock released. Defined only on macOS,
    # in a build with +preview-macos-un+. Mirrors notify-rust's re-export
    # of <tt>blocking::get_notification_settings</tt>
    # (<tt>src/macos/mod.rs:35-39</tt>; mac-usernotifications
    # <tt>src/auth.rs:108-115</tt>).
    #
    # === Example
    #
    #   Ferro::NotifyRust.get_notification_settings_blocking.authorization_status
    def self.get_notification_settings_blocking
      NotificationSettings.__send__(:from_native, Native.get_notification_settings_blocking)
    end

    # As NotifyRust.get_notification_settings_blocking, as a Future, which
    # an interrupt ends. Defined only on macOS, in a build with
    # +preview-macos-un+. Mirrors notify-rust's re-export of
    # +get_notification_settings+ (<tt>src/macos/mod.rs:41</tt>;
    # mac-usernotifications <tt>src/auth.rs:99-106</tt>).
    #
    # === Example
    #
    #   settings = Ferro::NotifyRust.get_notification_settings.value
    def self.get_notification_settings
      Future.__send__(:new) do
        NotificationSettings.__send__(:from_native, Native.get_notification_settings)
      end
    end

    module Builder
      # Sets the InterruptionLevel and returns the notification. macOS 12
      # and later read it. Defined only on macOS, in a build with
      # +preview-macos-un+. Mirrors <tt>Notification::interruption_level</tt>
      # (<tt>src/notification.rs:256-268</tt>).
      #
      # [level] InterruptionLevel.
      #
      # === Example
      #
      #   Ferro::NotifyRust::Notification.new.interruption_level(Ferro::NotifyRust::InterruptionLevel::Passive)
      def interruption_level(level)
        unless level.is_a?(InterruptionLevel)
          raise TypeError, "no implicit conversion of #{level.class} into Ferro::NotifyRust::InterruptionLevel"
        end

        __send__(:native_interruption_level, (_ = level).__send__(:to_native))
        self
      end

      # Sets the InterruptionLevel from +urgency+ and returns the
      # notification: an Urgency maps Low to Passive, Normal to Active,
      # and Critical to TimeSensitive, as notify-rust maps them; an
      # InterruptionLevel is set as it is. Defined on macOS only in a
      # build with +preview-macos-un+. Mirrors
      # <tt>Notification::urgency</tt>, which takes
      # <tt>impl Into<InterruptionLevel></tt>
      # (<tt>src/notification.rs:445-459</tt>,
      # <tt>src/macos/unusernotifications.rs:195-203</tt>).
      #
      # [urgency] Urgency, or InterruptionLevel.
      #
      # === Example
      #
      #   Ferro::NotifyRust::Notification.new.urgency(Ferro::NotifyRust::Urgency::Critical)
      def urgency(urgency)
        kind = { Urgency => :Urgency, InterruptionLevel => :InterruptionLevel }.find { |type, _| urgency.is_a?(type) }&.last
        raise TypeError, "no implicit conversion of #{urgency.class} into Ferro::NotifyRust::InterruptionLevel" unless kind

        __send__(:native_urgency, kind, (_ = urgency).__send__(:to_native))
        self
      end

      # Sets the identifier the notification is sent under, and returns
      # the notification: sending again under the same identifier replaces
      # the one macOS shows. +id+ is a NotificationId, or what
      # NotificationId.from takes: an Integer becomes
      # NotificationId::Xdg, sent as its digits, and a String
      # NotificationId::Mac. In a build with +preview-macos-un+ this
      # replaces the Integer-only +id+ of other builds. Mirrors
      # <tt>Notification::id</tt>, which takes
      # <tt>impl Into<NotificationId></tt>
      # (<tt>src/notification.rs:502-512</tt>).
      #
      # [id] NotificationId, String, or Integer from 0 to <tt>2**32 - 1</tt>.
      #
      # === Example
      #
      #   Ferro::NotifyRust::Notification.new.summary("Volume 40%").id("volume").show
      def id(id)
        id = NotificationId.from(id) unless id.is_a?(NotificationId)
        __send__(:native_id, (_ = id).__send__(:to_native))
        self
      end

      # Sends a copy of the notification to the notification center, as
      # Builder#show does, when the Future's +value+ runs, and finishes
      # with its NotificationHandle. The wait for the center ends on an
      # interrupt, and needs no run loop. Defined only on macOS, in a
      # build with +preview-macos-un+, and on Linux. Mirrors
      # <tt>Notification::show_async</tt>
      # (<tt>src/notification.rs:574-580</tt>).
      #
      # === Example
      #
      #   handle = Ferro::NotifyRust::Notification.new.summary("Hi").show_async.value
      def show_async
        copy = finalize
        Future.__send__(:new) { copy.__send__(:native_show_async) }
      end
    end

    class NotificationHandle
      include Builder
      include NsNotificationExt

      # The NotificationId the notification was sent under:
      # NotificationId::Mac holding the request's identifier, which macOS
      # made up unless Builder#id set one. Defined only on macOS, in a
      # build with +preview-macos-un+, and on Linux. Mirrors
      # <tt>NotificationHandle::id</tt>
      # (<tt>src/macos/unusernotifications.rs:61-64</tt>).
      #
      # === Example
      #
      #   Ferro::NotifyRust::Notification.new.summary("Hi").show.id
      #   # => #<Ferro::NotifyRust::NotificationId::Mac ...>
      def id
        _, identifier = native_un_handle_id
        NotificationId::Mac.new(identifier)
      end

      # Sends the notification again, changed through the handle's
      # setters, under the same identifier, so macOS replaces the one it
      # shows, and returns +nil+. It blocks on the main thread's run loop,
      # as Builder#show does, with Ruby's global VM lock released. Raises
      # Error::MacUserNotifications. A frozen handle raises +FrozenError+.
      # Mirrors <tt>NotificationHandle::update</tt>
      # (<tt>src/macos/unusernotifications.rs:79-88</tt>).
      #
      # === Example
      #
      #   handle = Ferro::NotifyRust::Notification.new.summary("1%").show
      #   handle.summary("50%")
      #   handle.update
      def update
        native_update
        nil
      end

      # As #update, as a Future, which needs no run loop and which an
      # interrupt ends. Mirrors <tt>NotificationHandle::update_async</tt>
      # (<tt>src/macos/unusernotifications.rs:90-96</tt>).
      #
      # === Example
      #
      #   handle.summary("done").update_async.value
      def update_async
        Future.__send__(:new) { native_update_async }
      end

      # Asks the notification center to remove the notification and
      # returns +nil+ at once, before it is gone. The handle stays usable,
      # as notify-rust's +close+ borrows it here. Mirrors
      # <tt>NotificationHandle::close</tt>
      # (<tt>src/macos/unusernotifications.rs:98-101</tt>).
      #
      # === Example
      #
      #   handle.close
      def close
        native_close
        nil
      end

      # As #close, as a Future whose +value+ returns +nil+ once the
      # notification center has removed it. Mirrors
      # <tt>NotificationHandle::close_async</tt>
      # (<tt>src/macos/unusernotifications.rs:103-107</tt>).
      #
      # === Example
      #
      #   handle.close_async.value
      def close_async
        Future.__send__(:new) { native_close_async }
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
