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
    # SPDX-SnippetCopyrightText: 2017 Hendrik Sollich
    # SPDX-SnippetComment: the macOS API and its documentation from
    #   notify-rust 4.19.0 src/macos/nsusernotifications.rs,
    #   src/notification.rs:521-537, src/lib.rs:229-233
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

    class Error
      # The macOS notification center refused: notify-rust's error around
      # mac-notification-sys's. notify-rust keeps that error in a private
      # field, so neither Rust nor Ruby code can take it out; the message
      # is its text, and #debug shows it. NotifyRust.set_application
      # raises mac-notification-sys's own error instead, a MacOsError.
      # Defined only on macOS.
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

    # mac-notification-sys's error, which notify-rust re-exports as
    # <tt>error::MacOsError</tt> and NotifyRust.set_application raises.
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
    # text Rust formats; +inspect+ stays Ruby's. Defined only on macOS.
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
    # MacOsError::Application holds one. Defined only on macOS.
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
    # Defined only on macOS.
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
    # copy would undo this. Defined only on macOS. Mirrors
    # mac-notification-sys's +set_application+ (<tt>src/lib.rs:146-158</tt>).
    #
    # [bundle_ident] String.
    #
    # === Example
    #
    #   Ferro::NotifyRust.set_application(Ferro::NotifyRust.get_bundle_identifier_or_default("Safari"))
    def self.set_application(bundle_ident)
      failure = Native.set_application(NotifyRust.__send__(:string, bundle_ident))
      if failure
        outer, leaf, name = failure
        raise MacOsError.__send__(:from_native, outer, leaf, name)
      end

      nil
    end

    # The bundle identifier of the application named +app_name+, found by
    # AppleScript, or <tt>"com.apple.Finder"</tt> when there is none. It
    # releases Ruby's global VM lock while the script runs. Defined only on
    # macOS. Mirrors mac-notification-sys's
    # +get_bundle_identifier_or_default+ (<tt>src/lib.rs:119-123</tt>).
    #
    # [app_name] String, such as <tt>"Safari"</tt>.
    #
    # === Example
    #
    #   Ferro::NotifyRust.get_bundle_identifier_or_default("Finder") # => "com.apple.finder"
    def self.get_bundle_identifier_or_default(app_name)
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
      # one: nothing is sent until a wait sends it, or the handle's scope
      # ends. With a block, yields the handle and returns the block's
      # value, and the end of the block sends the notification unless a
      # wait inside it did. Without one, sends at once and returns the
      # handle used up, since Ruby has no point where it drops. Rust moves
      # the notification into the handle; Ruby keeps yours, so the handle
      # holds a copy. notify-rust means to make this private in 5.0
      # ("TODO: make private in 5.0"); Builder#show is the usual way.
      # Defined only on macOS. Mirrors <tt>NotificationHandle::new</tt>
      # (<tt>src/macos/nsusernotifications.rs:14-20</tt>).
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

    class Notification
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

        native_schedule(time.to_i)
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
        native_schedule_raw(timestamp)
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

    class Notification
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
        native_reply(placeholder)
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
