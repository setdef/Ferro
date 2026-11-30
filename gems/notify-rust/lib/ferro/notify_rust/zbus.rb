# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "ferro/notify_rust/ferro_notify_rust"
require_relative "features"
require_relative "error"
require_relative "builder"
require_relative "notification_handle"
require_relative "notification_response"
require_relative "future"
require_relative "linux"

# notify-rust compiles its zbus stack, with its async API and its Zbus
# error, only for its XDG platforms with its z feature, the default
# (src/notification.rs:547-565, src/xdg/mod.rs:182-238,
# src/error.rs:31-32). A build without it sends through dbus-rs alone.
return unless Ferro::NotifyRust.const_get(:PLATFORM) == :linux && Ferro::NotifyRust::FEATURES.include?("z")

module Ferro
  module NotifyRust
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: MIT OR Apache-2.0
    # SPDX-SnippetCopyrightText: 2017 Hendrik Sollich
    # SPDX-SnippetComment: the XDG API and its documentation from
    #   notify-rust 4.19.0 src/xdg/mod.rs, src/image.rs, src/hints.rs:53-55,
    #   src/notification.rs:178-183, 214-223, 304-347, 415-419,
    #   547-565, src/lib.rs:237-244, and src/miniver.rs:4-45
    #++

    class Error
      class Zbus < Error
      end
    end

    module Builder
      def show_async
        copy = finalize
        Future.__send__(:new) { copy.__send__(:native_show_async) }
      end

      def show_async_at_bus(sub_bus)
        copy = finalize
        sub_bus = NotifyRust.__send__(:string, sub_bus)
        Future.__send__(:new) { copy.__send__(:native_show_async_at_bus, sub_bus) }
      end
    end

    class NotificationHandle
      def close_async
        Future.__send__(:new) do
          native_close_async
          nil
        end
      end

      def wait_for_action_async(&block)
        raise ArgumentError, "no block given; wait_for_action_async calls it with the response" unless block

        Future.__send__(:new) do
          tag = native_wait_for_action_async
          block.call(NotificationResponse.__send__(:from_native, tag)) unless tag.nil?
          nil
        end
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
