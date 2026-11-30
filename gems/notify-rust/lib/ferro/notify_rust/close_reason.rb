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
    # SPDX-SnippetComment: CloseReason and its documentation from
    #   notify-rust 4.19.0 src/response.rs:8-45
    #++

    module CloseReason
      class Unit # :nodoc:
        include UnitVariant
        include CopyValue
        include CloseReason

        def initialize(name)
          @name = name
          freeze
        end

        private def to_native
          @name
        end
      end
      private_constant :Unit

      Expired = Unit.new(:Expired)

      Dismissed = Unit.new(:Dismissed)

      CloseAction = Unit.new(:CloseAction)

      class Other
        include TupleVariant
        include CopyValue
        include CloseReason

        def initialize(raw_reason)
          hold(Field.u32(raw_reason))
        end

        private def to_native
          (_ = @fields).first
        end
      end

      def self.from(raw_reason)
        from_native(Native.close_reason_from(raw_reason))
      end

      def self.from_native(tag) # :nodoc:
        case tag
        when :Expired then Expired
        when :Dismissed then Dismissed
        when :CloseAction then CloseAction
        else Other.new(tag)
        end
      end
      private_class_method :from_native

      def self.tag_of(reason) # :nodoc:
        raise TypeError, "no implicit conversion of #{reason.class} into Ferro::NotifyRust::CloseReason" unless reason.is_a?(CloseReason)

        (_ = reason).__send__(:to_native)
      end
      private_class_method :tag_of

      def debug
        Native.close_reason_debug(__send__(:to_native))
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
