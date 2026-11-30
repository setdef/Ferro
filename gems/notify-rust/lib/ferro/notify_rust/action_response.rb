# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "ferro/notify_rust/ferro_notify_rust"
require_relative "close_reason"

module Ferro
  module NotifyRust
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: MIT OR Apache-2.0
    # SPDX-SnippetCopyrightText: 2017 Hendrik Sollich
    # SPDX-SnippetComment: ActionResponse and its documentation from
    #   notify-rust 4.19.0 src/response.rs:104-122
    #++

    module ActionResponse
      include ByIdentity

      class Custom
        include TupleVariant
        include ActionResponse

        def initialize(key)
          hold(Field.string(key))
        end

        private def to_native
          [:Custom, (_ = @fields).first]
        end
      end

      class Closed
        include TupleVariant
        include ActionResponse

        def initialize(reason)
          hold(Field.of(CloseReason, reason))
        end

        private def to_native
          [:Closed, CloseReason.__send__(:tag_of, (_ = @fields).first)]
        end
      end

      def self.from(key)
        from_native(Native.action_response_from(NotifyRust.__send__(:string, key)))
      end

      def self.from_native(tag) # :nodoc:
        name, value = tag
        (name == :Custom) ? Custom.new(String(value)) : Closed.new(CloseReason.__send__(:from_native, value))
      end
      private_class_method :from_native

      def debug
        Native.action_response_debug(__send__(:to_native))
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
