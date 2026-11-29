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
      # The macOS notification center refused: notify-rust's error around
      # mac-notification-sys's. notify-rust keeps that error in a private
      # field, so neither Rust nor Ruby code can take it out; the message
      # is its text, and #debug shows it. NotifyRust.set_application
      # raises mac-notification-sys's own error instead, a MacOsError;
      # in a build with +preview-macos-un+, where notify-rust exports no
      # name for that error, it raises this class, whose message and
      # #debug are then that error's. Defined only on macOS.
      #
      # === Example
      #
      #   begin
      #     Ferro::NotifyRust::Notification.new.summary("too late").schedule(::Time.now - 60)
      #   rescue Ferro::NotifyRust::Error::MacNotificationSys => e
      #     e.message # => "Can not schedule notification in the past"
      #   end
      class MacNotificationSys < Error
      end
    end

    # Makes notifications come from the application with bundle identifier
    # +bundle_ident+, such as <tt>"com.apple.Safari"</tt>: its name and icon
    # show on them. macOS does not let a program set a notification's icon,
    # but it can pretend to be another app.
    #
    # It works by replacing what <tt>NSBundle.mainBundle</tt> reports as its
    # bundle identifier, once per process. The first call wins: a second
    # raises MacOsError::Application holding ApplicationError::AlreadySet,
    # and so does a call after the first notification, which sets the
    # default (<tt>com.apple.Finder</tt>). An identifier no installed
    # application has raises MacOsError::Application holding
    # ApplicationError::CouldNotSet, and notifications then come from
    # Terminal. These are mac-notification-sys's errors, which
    # +set_application+ returns as they are. No other library in the
    # process may link notify-rust or mac-notification-sys, since a second
    # copy would undo this.
    #
    # In a build with notify-rust's +preview-macos-un+ feature, notify-rust
    # deprecates it, "these functions have no effect in this
    # configuration", and it warns so, in Ruby's +deprecated+ category,
    # which Ruby prints only while <tt>Warning[:deprecated]</tt> is on.
    # mac-notification-sys still replaces the identifier there, so in a
    # process that is not part of an application bundle every call that
    # would reach +UNUserNotificationCenter+ afterwards raises
    # MacOsError::NoBundleIdentifier, since the center would end the
    # process. A failure raises Error::MacNotificationSys there, with
    # mac-notification-sys's message and +Debug+ text, since notify-rust
    # exports no name for that error in this build. Defined only on macOS.
    # Mirrors mac-notification-sys's +set_application+
    # (<tt>src/lib.rs:146-158</tt>), which notify-rust re-exports
    # (<tt>src/macos/mod.rs:16-21</tt>).
    #
    # [bundle_ident] String.
    #
    # === Example
    #
    #   Ferro::NotifyRust.set_application(Ferro::NotifyRust.get_bundle_identifier_or_default("Safari"))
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

    # set_application in a build with +preview-macos-un+, which warns and
    # raises Error::MacNotificationSys.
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

    # The bundle identifier of the application named +app_name+, found by
    # AppleScript, or <tt>"com.apple.Finder"</tt> when there is none. It
    # releases Ruby's global VM lock while the script runs. In a build with
    # +preview-macos-un+ it warns, as set_application does. Defined only
    # on macOS. Mirrors mac-notification-sys's
    # +get_bundle_identifier_or_default+ (<tt>src/lib.rs:119-123</tt>).
    #
    # [app_name] String, such as <tt>"Safari"</tt>.
    #
    # === Example
    #
    #   Ferro::NotifyRust.get_bundle_identifier_or_default("Finder") # => "com.apple.finder"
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
      # A handle holding a copy of +notification+, as Builder#show makes
      # one, and with the same block: the block is the handle's scope.
      # Rust moves the notification into the handle; Ruby keeps yours, so
      # the handle holds a copy. notify-rust means to make this private in
      # 5.0 ("TODO: make private in 5.0"); Builder#show is the usual way.
      #
      # Without +preview-macos-un+, nothing is sent until a wait sends it,
      # or the handle's scope ends: without a block it sends at once and
      # returns the handle used up, since Ruby has no point where it drops.
      # With +preview-macos-un+, it sends at once, as Builder#show does,
      # and returns a live handle; notify-rust panics when the notification
      # center refuses the notification, which raises Error with the
      # message <tt>notify-rust panicked: UNUserNotificationCenter: failed
      # to deliver notification: ...</tt>. Defined only on macOS. Mirrors
      # <tt>NotificationHandle::new</tt>
      # (<tt>src/macos/nsusernotifications.rs:14-20</tt>,
      # <tt>src/macos/unusernotifications.rs:25-40</tt>).
      #
      # [notification] Notification.
      #
      # === Example
      #
      #   notification = Ferro::NotifyRust::Notification.new.summary("Hi").action("ok", "OK")
      #   Ferro::NotifyRust::NotificationHandle.new(notification) do |handle|
      #     handle.wait_for_action { |action| puts action }
      #   end
      def self.new(notification)
        unless notification.is_a?(Notification)
          raise TypeError, "no implicit conversion of #{notification.nil? ? 'nil' : notification.class} into Ferro::NotifyRust::Notification"
        end

        handle = Native.notification_handle_new(notification)
        return scope(handle, :new) unless block_given?

        scope(handle, :new) { |held| yield held }
      end
    end

    module Builder
      # Schedules a copy of the notification for +time+, a Ruby ::Time, read to
      # the second, and returns a NotificationHandle holding no
      # notification, as notify-rust's does, whose first wait returns at
      # once without calling its block and uses it up. Raises
      # Error::MacNotificationSys, with the message <tt>Can not schedule
      # notification in the past</tt>, for a time in the past. Defined
      # only on macOS. Mirrors
      # <tt>Notification::schedule</tt> (<tt>src/notification.rs:521-528</tt>),
      # which takes a chrono <tt>DateTime</tt>.
      #
      # [time] ::Time.
      #
      # === Example
      #
      #   Ferro::NotifyRust::Notification.new.summary("Stand up").schedule(::Time.now + 3600)
      def schedule(time)
        raise TypeError, "no implicit conversion of #{time.class} into Time" unless time.is_a?(::Time)

        __send__(:native_schedule, time.to_i)
      end

      # Schedules a copy of the notification for +timestamp+, seconds since
      # the Unix epoch, as #schedule does. Defined only on macOS. Mirrors
      # <tt>Notification::schedule_raw</tt>
      # (<tt>src/notification.rs:530-537</tt>).
      #
      # [timestamp] Float, or another Numeric.
      #
      # === Example
      #
      #   Ferro::NotifyRust::Notification.new.summary("Stand up").schedule_raw(::Time.now.to_f + 3600)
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
      # Shows a text field the user can reply in, with +placeholder+ in it
      # until they type, and returns the notification. Defined only on
      # macOS, as notify-rust compiles it there.
      #
      # The text the user submits arrives as NotificationResponse::Reply,
      # through NotificationHandle#wait_for_response;
      # NotificationHandle#wait_for_action passes it as though it were an
      # action's identifier, and cannot tell the two apart. The macOS
      # notification center cannot show a text field and action buttons
      # at once, so the field replaces any actions added with
      # Builder#action; notify-rust then logs a warning through Rust's
      # +log+ crate, which nothing in the gem prints. notify-rust keeps the
      # placeholder in a private field, so no method reads it back;
      # Notification#debug shows it. Mirrors <tt>Notification::reply</tt>
      # (<tt>src/notification.rs:239-254</tt>).
      #
      # [placeholder] String.
      #
      # === Example
      #
      #   Ferro::NotifyRust::Notification.new.summary("Lunch?").reply("Where to?").show do |handle|
      #     handle.wait_for_response do |response|
      #       puts response.to_a.first if response.is_a?(Ferro::NotifyRust::NotificationResponse::Reply)
      #     end
      #   end
      def reply(placeholder)
        __send__(:native_reply, placeholder)
        self
      end
    end

    # Options that only exist on macOS's notification center, the
    # +NSUserNotificationCenter+ backend notify-rust builds: the label of
    # the close button, and the label of the button that opens the
    # actions.
    #
    # notify-rust adds them as a trait, +NsNotificationExt+, which it
    # implements for its +Notification+ and exports on macOS. Rust brings
    # a trait's methods into scope with +use+; this module is included in
    # Notification, so its methods are there already. Both labels sit in
    # private fields notify-rust reads only when it sends, so no method
    # reads them back; Notification#debug shows them. Defined only on
    # macOS.
    #
    # Mirrors notify-rust's +NsNotificationExt+
    # (<tt>src/macos/ns_ext.rs:3-31</tt>).
    #
    # === Example
    #
    #   Ferro::NotifyRust::Notification.new
    #     .summary("Pick a pill")
    #     .action("red", "Red Pill")
    #     .action("blue", "Blue Pill")
    #     .actions_label("Pills")
    #     .close_button("Neither")
    #     .show
    module NsNotificationExt
      # Sets the label of the close button, and returns the notification.
      # Clicking it is reported as CloseReason::Dismissed. Mirrors
      # <tt>NsNotificationExt::close_button</tt>
      # (<tt>src/macos/ns_ext.rs:22-25</tt>).
      #
      # [label] String.
      #
      # === Example
      #
      #   Ferro::NotifyRust::Notification.new.summary("Saved").close_button("Got it")
      def close_button(label)
        __send__(:native_close_button, label)
        self
      end

      # Sets the label of the button that opens the actions dropdown, and
      # returns the notification. The dropdown appears only when more than
      # one action is added (Builder#action); the label is
      # <tt>"Options"</tt> until you set one. Mirrors
      # <tt>NsNotificationExt::actions_label</tt>
      # (<tt>src/macos/ns_ext.rs:27-30</tt>).
      #
      # [label] String.
      #
      # === Example
      #
      #   Ferro::NotifyRust::Notification.new.action("a", "A").action("b", "B").actions_label("Choose")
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
