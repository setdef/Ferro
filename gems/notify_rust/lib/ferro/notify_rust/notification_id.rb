# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "ferro/notify_rust/ferro_notify_rust"

module Ferro
  module NotifyRust
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: MIT OR Apache-2.0
    # SPDX-SnippetCopyrightText: 2017 Hendrik Sollich
    # SPDX-SnippetComment: NotificationId and its documentation from
    #   notify-rust 4.19.0 src/notification_id.rs:1-44
    #++

    module NotificationId
      include HashByIdentity

      class Xdg
        include TupleVariant
        include NotificationId

        def initialize(value)
          hold(Field.u32(value))
        end

        private def to_native
          [:Xdg, (_ = @fields).first]
        end
      end

      class Mac
        include TupleVariant
        include NotificationId

        def initialize(value)
          hold(Field.string(value))
        end

        private def to_native
          [:Mac, (_ = @fields).first]
        end
      end

      def self.from(value)
        name, id = Native.notification_id_from(value)
        (name == :Xdg) ? Xdg.new(Integer(id)) : Mac.new(String(id))
      end

      def debug
        Native.notification_id_debug(__send__(:to_native))
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
