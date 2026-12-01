# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT
#++

require "ferro/rfd/ferro_rfd"
require_relative "tuple_variant"

module Ferro
  module Rfd
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: MIT
    # SPDX-SnippetCopyrightText: 2022 Bartłomiej Maryńczak
    # SPDX-SnippetComment: MessageButtons and set_buttons' docs from rfd 0.18.0
    #   src/message_dialog.rs:56-65, 161-177
    #++

    module MessageButtons
      class Value # :nodoc:
        include MessageButtons

        private_class_method :new

        def initialize(name)
          @name = name
          freeze
        end

        private def initialize_copy(original)
          super
          freeze
        end

        private def marshal_dump
          @name
        end

        private def marshal_load(name)
          initialize(name)
        end

        private attr_reader :name
      end
      private_constant :Value

      Ok = Value.__send__(:new, :Ok)

      OkCancel = Value.__send__(:new, :OkCancel)

      YesNo = Value.__send__(:new, :YesNo)

      YesNoCancel = Value.__send__(:new, :YesNoCancel)

      class OkCustom
        include TupleVariant
        include MessageButtons

        def initialize(ok)
          hold(ok)
        end

        def deconstruct
          @fields
        end

        def to_a
          deconstruct
        end
      end

      class OkCancelCustom
        include TupleVariant
        include MessageButtons

        def initialize(ok, cancel)
          hold(ok, cancel)
        end

        def deconstruct
          @fields
        end

        def to_a
          deconstruct
        end
      end

      class YesNoCancelCustom
        include TupleVariant
        include MessageButtons

        def initialize(yes, no, cancel)
          hold(yes, no, cancel)
        end

        def deconstruct
          @fields
        end

        def to_a
          deconstruct
        end
      end

      def debug
        Native.message_buttons_debug(MessageButtons.__send__(:variant, self))
      end

      def self.default
        Ok
      end

      def self.variant(buttons) # :nodoc:
        case buttons
        when Value then [buttons.__send__(:name)]
        when OkCustom then [:OkCustom, *labels(buttons)]
        when OkCancelCustom then [:OkCancelCustom, *labels(buttons)]
        when YesNoCancelCustom then [:YesNoCancelCustom, *labels(buttons)]
        else raise TypeError, "wrong argument type #{buttons.class} (expected #{self})"
        end
      end
      private_class_method :variant

      def self.labels(buttons) # :nodoc:
        buttons.deconstruct.map { |text| Rfd.__send__(:string, text) }
      end
      private_class_method :labels
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
