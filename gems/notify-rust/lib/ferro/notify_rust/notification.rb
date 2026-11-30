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

    class Notification
      include Builder

      def self.default
        new
      end

      def debug
        native_debug
      end

      class Snapshot # :nodoc:
        def initialize(notification)
          @notification = notification
          freeze
        end

        attr_reader :notification

        def marshal_dump
          raise TypeError, "no _dump_data is defined for class Ferro::NotifyRust::Notification"
        end
      end
      private_constant :Snapshot

      private def _dump_data
        Ractor.make_shareable(Snapshot.new(dup.freeze))
      end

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
