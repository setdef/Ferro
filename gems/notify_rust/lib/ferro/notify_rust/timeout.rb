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
    # SPDX-SnippetComment: Timeout, its documentation, and its conversions
    #   from notify-rust 4.19.0 src/timeout.rs:1-78 and
    #   src/notification.rs:354-393
    #++

    module Timeout
      include HashByIdentity

      class Unit # :nodoc:
        include UnitVariant
        include CopyValue
        include Timeout

        def initialize(name)
          @name = name
          freeze
        end

        private def to_native
          @name
        end
      end
      private_constant :Unit

      Default = Unit.new(:Default)

      Never = Unit.new(:Never)

      class Milliseconds
        include TupleVariant
        include CopyValue
        include Timeout

        def initialize(value)
          hold(Field.u32(value))
        end

        private def to_native
          (_ = @fields).first
        end
      end

      def self.default
        Default
      end

      def self.from(value)
        return from_native(Native.timeout_from_duration(_ = Float(value))) if value.is_a?(Numeric) && !value.is_a?(Integer)

        from_native(Native.timeout_from_i32(value))
      end

      def self.from_str(string)
        from_native(Native.timeout_from_str(NotifyRust.__send__(:string, string)))
      end

      def self.from_native(tag) # :nodoc:
        case tag
        when :Default then Default
        when :Never then Never
        else Milliseconds.new(tag)
        end
      end
      private_class_method :from_native

      def to_i
        Native.timeout_to_i32(__send__(:to_native))
      end

      def debug
        Native.timeout_debug(__send__(:to_native))
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
