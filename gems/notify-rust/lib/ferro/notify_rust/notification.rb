# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "ferro/notify_rust/ferro_notify_rust"
require_relative "builder"

module Ferro
  module NotifyRust
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: MIT OR Apache-2.0
    # SPDX-SnippetCopyrightText: 2017 Hendrik Sollich
    # SPDX-SnippetComment: Notification and its documentation from
    #   notify-rust 4.19.0 src/notification.rs:35-137
    #++

    # A desktop notification, configured step by step and then shown.
    #
    # A notification has a summary, a body, an icon, actions, hints, and a
    # timeout, and each platform reads a different subset of them.
    # Assembling those for D-Bus, the macOS notification center, or a
    # Windows toast by hand means three different APIs.
    #
    # This class is notify-rust's builder. Each setter (from Builder)
    # returns the notification, so calls chain, and Builder#show sends it.
    # Most fields start empty; +appname+ starts as the name of the running
    # executable, which some desktops use to group notifications.
    #
    # +dup+ and +clone+ copy the notification, as Rust's +Clone+ does, and
    # Builder#finalize returns a copy too. A frozen notification refuses
    # its setters, and can be shared between Ractors. #debug shows
    # notify-rust's own +Debug+ text; +inspect+ stays Ruby's.
    #
    # Mirrors notify-rust's +Notification+ (<tt>src/notification.rs:35-137</tt>).
    #
    # === Examples
    #
    #   Ferro::NotifyRust::Notification.new
    #     .summary("☝️ A notification")
    #     .show
    #
    #   Ferro::NotifyRust::Notification.new
    #     .summary("Category:email")
    #     .body("This has nothing to do with emails.\nIt should not go away until you acknowledge it.")
    #     .icon("thunderbird")
    #     .appname("thunderbird")
    #     .hint(Ferro::NotifyRust::Hint::Category.new("email"))
    #     .hint(Ferro::NotifyRust::Hint::Resident.new(true)) # this is not supported by all implementations
    #     .timeout(Ferro::NotifyRust::Timeout::Never) # this however is
    #     .show
    class Notification
      include Builder

      ##
      # :singleton-method: new
      # Creates an empty notification whose +appname+ is the executable's
      # name. Mirrors <tt>Notification::new</tt>
      # (<tt>src/notification.rs:129-137</tt>).
      #
      # === Example
      #
      #   notification = Ferro::NotifyRust::Notification.new

      # The same empty notification as Notification.new, which notify-rust
      # builds through +Default+. Mirrors <tt>impl Default for
      # Notification</tt> (<tt>src/notification.rs:604-660</tt>).
      #
      # === Example
      #
      #   Ferro::NotifyRust::Notification.default.summary # => ""
      def self.default
        new
      end

      # notify-rust's +Debug+ text for the notification, formatted by Rust:
      # every field, private ones included. +inspect+ stays Ruby's. Mirrors
      # notify-rust's <tt>#[derive(Debug)]</tt> on +Notification+
      # (<tt>src/notification.rs:49</tt>).
      #
      # === Example
      #
      #   Ferro::NotifyRust::Notification.new.summary("Hi").debug # => "Notification { appname: \"ruby\", summary: \"Hi\", ... }"
      def debug
        native_debug
      end

      # What a Notification hands another Ractor on Ruby 4.1: a frozen copy,
      # shareable, so Ruby passes it by reference and the receiver copies it
      # again into a Notification of its own (Notification#_load_data).
      # Ruby 4.1 copies a typed data object for another Ractor only through
      # its Marshal hooks, where Ruby 4.0 cloned it. notify-rust gives a
      # Notification no serialized form, so Marshal still refuses one in the
      # words it used before. Private to the gem.
      class Snapshot # :nodoc:
        # [notification] a frozen Notification.
        def initialize(notification)
          @notification = notification
          freeze
        end

        # The frozen copy.
        attr_reader :notification

        # Refuses Marshal, which reaches here from Notification#_dump_data,
        # with the TypeError Ruby raised before Notification had the hook.
        def marshal_dump
          raise TypeError, "no _dump_data is defined for class Ferro::NotifyRust::Notification"
        end
      end
      private_constant :Snapshot

      # Ruby 4.1's hook for copying the notification to another Ractor: a
      # shareable Snapshot of a frozen copy, as notify-rust's +Clone+ makes.
      private def _dump_data
        Ractor.make_shareable(Snapshot.new(dup.freeze))
      end

      # Copies +snapshot+, from #_dump_data, into this notification, which
      # the receiving Ractor allocated, as +initialize_copy+ does; a frozen
      # notification raises +FrozenError+, and anything but a Snapshot
      # +TypeError+.
      private def _load_data(snapshot)
        raise TypeError, "no implicit conversion of #{snapshot.class} into a Ferro::NotifyRust::Notification snapshot" unless snapshot.is_a?(Snapshot)

        initialize_copy((_ = snapshot).notification)
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
