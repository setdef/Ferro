# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "ferro/notify_rust/ferro_notify_rust"
require_relative "close_reason"
require_relative "notification_response"
require_relative "features"

module Ferro
  module NotifyRust
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: MIT OR Apache-2.0
    # SPDX-SnippetCopyrightText: 2017 Hendrik Sollich
    # SPDX-SnippetComment: NotificationHandle's waits and their documentation
    #   from notify-rust 4.19.0 src/xdg/mod.rs:67-288,
    #   src/macos/nsusernotifications.rs:5-139, src/windows.rs:99-144
    #++

    class NotificationHandle
      private_class_method :new

      SENDS_AT_DROP = NotifyRust.const_get(:PLATFORM) == :macos && !FEATURES.include?("preview-macos-un")
      private_constant :SENDS_AT_DROP

      def self.scope(handle, by) # :nodoc:
        unless block_given?
          # Only notify-rust's NSUserNotificationCenter handle sends when
          # it drops (src/macos/nsusernotifications.rs:142-162); the
          # Linux, Windows, and UNUserNotificationCenter shows have sent
          # already and return a live handle (src/xdg/mod.rs:414-416,
          # src/windows.rs:14-48, src/macos/unusernotifications.rs:273-283).
          handle.__send__(:release, by) if SENDS_AT_DROP
          return handle
        end

        begin
          yield handle
        ensure
          handle.__send__(:release, by)
        end
      end
      private_class_method :scope

      def debug
        native_debug
      end

      def wait_for_action
        raise ArgumentError, "no block given; wait_for_action calls it with the action" unless block_given?

        action = native_wait_for_action
        yield action unless action.nil?
        nil
      end

      def wait_for_response
        raise ArgumentError, "no block given; wait_for_response calls it with the response" unless block_given?

        tag = native_wait_for_response
        yield NotificationResponse.__send__(:from_native, tag) unless tag.nil?
        nil
      end

      def on_close
        raise ArgumentError, "no block given; on_close calls it with the reason" unless block_given?

        tag = native_on_close
        yield CloseReason.__send__(:from_native, tag) unless tag.nil?
        nil
      end

      private def release(by)
        native_release(by)
        self
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
