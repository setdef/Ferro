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
    # SPDX-SnippetComment: Urgency, its documentation, and its conversions
    #   from notify-rust 4.19.0 src/urgency.rs:3-75
    #++

    class Urgency
      include UnitVariant
      include CopyValue

      private_class_method :new

      def initialize(name) # :nodoc:
        @name = name
        freeze
      end

      def debug
        Native.urgency_debug(@name)
      end

      def to_i
        Native.urgency_to_i(@name)
      end

      Low = new(:Low)

      Normal = new(:Normal)

      Critical = new(:Critical)

      def self.try_from(string)
        from_native(Native.urgency_try_from(NotifyRust.__send__(:string, string)))
      end

      def self.from(value)
        from_native(Native.urgency_from(value))
      end

      def self.from_native(name) # :nodoc:
        { Low: Low, Normal: Normal, Critical: Critical }.fetch(name)
      end
      private_class_method :from_native

      private def to_native
        @name
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
