# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "ferro/notify_rust/ferro_notify_rust"
require_relative "features"
require_relative "timeout"

module Ferro
  module NotifyRust
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: MIT OR Apache-2.0
    # SPDX-SnippetCopyrightText: 2017 Hendrik Sollich
    # SPDX-SnippetComment: the setters, fields, and their documentation of
    #   notify-rust 4.19.0's Notification, src/notification.rs:35-519
    #++

    module Builder
      NONE = Object.new.freeze
      private_constant :NONE

      def appname(appname = NONE)
        return __send__(:native_field, :appname).freeze if NONE.equal?(appname)

        __send__(:native_appname, appname)
        self
      end

      def appname=(appname)
        __send__(:native_set_field, :appname, appname)
      end

      def summary(summary = NONE)
        return __send__(:native_field, :summary).freeze if NONE.equal?(summary)

        __send__(:native_summary, summary)
        self
      end

      def summary=(summary)
        __send__(:native_set_field, :summary, summary)
      end

      def subtitle(subtitle = NONE)
        return __send__(:native_field, :subtitle)&.freeze if NONE.equal?(subtitle)

        __send__(:native_subtitle, subtitle)
        self
      end

      def subtitle=(subtitle)
        __send__(:native_set_field, :subtitle, subtitle)
      end

      def body(body = NONE)
        return __send__(:native_field, :body).freeze if NONE.equal?(body)

        __send__(:native_body, body)
        self
      end

      def body=(body)
        __send__(:native_set_field, :body, body)
      end

      def icon(icon = NONE)
        return __send__(:native_field, :icon).freeze if NONE.equal?(icon)

        __send__(:native_icon, icon)
        self
      end

      def icon=(icon)
        __send__(:native_set_field, :icon, icon)
      end

      def auto_icon
        __send__(:native_auto_icon)
        self
      end

      def image_path(path)
        __send__(:native_image_path, path)
        self
      end

      def sound_name(name)
        __send__(:native_sound_name, name)
        self
      end

      def timeout(timeout = NONE)
        return Timeout.__send__(:from_native, __send__(:native_field, :timeout)) if NONE.equal?(timeout)

        timeout = Timeout.from(timeout) if timeout.is_a?(Numeric)
        __send__(:native_timeout, timeout_tag(timeout))
        self
      end

      def timeout=(timeout)
        __send__(:native_set_field, :timeout, timeout_tag(timeout))
      end

      def actions(actions = NONE)
        return __send__(:native_field, :actions).each(&:freeze).freeze if NONE.equal?(actions)

        warn "please use .action() only", category: :deprecated, uplevel: 1
        __send__(:native_actions, actions)
        self
      end

      def actions=(actions)
        __send__(:native_set_field, :actions, actions)
      end

      def action(identifier, label)
        __send__(:native_action, identifier, label)
        self
      end

      # notify-rust's preview-macos-un replaces id(u32) with one that takes
      # a NotificationId (src/notification.rs:489-512), which
      # user_notifications.rb defines in that build.
      unless NotifyRust.const_get(:PLATFORM) == :macos && FEATURES.include?("preview-macos-un")
        def id(id)
          __send__(:native_id, id)
          self
        end
      end

      def finalize
        # Ruby passes the class, since magnus's class() answers the singleton
        # class of an object that has one, and a copy must not inherit the
        # receiver's singleton methods.
        __send__(:native_finalize, (Notification === self) ? self.class : Notification)
      end

      def show(&)
        NotificationHandle.__send__(:scope, __send__(:native_show), :show, &)
      end

      private def timeout_tag(timeout)
        raise TypeError, "no implicit conversion of #{timeout.class} into Ferro::NotifyRust::Timeout" unless timeout.is_a?(Timeout)

        (_ = timeout).__send__(:to_native)
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
