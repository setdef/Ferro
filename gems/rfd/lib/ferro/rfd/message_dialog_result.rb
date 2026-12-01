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
    # SPDX-SnippetComment: MessageDialogResult from rfd 0.18.0
    #   src/message_dialog.rs:179-187
    #++

    module MessageDialogResult
      class Value # :nodoc:
        include MessageDialogResult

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

        def to_s
          Native.message_dialog_result_display([name])
        end

        def ==(other)
          other.instance_of?(Value) && name == other.__send__(:name)
        end

        private attr_reader :name
      end
      private_constant :Value

      Yes = Value.__send__(:new, :Yes)

      No = Value.__send__(:new, :No)

      Ok = Value.__send__(:new, :Ok)

      Cancel = Value.__send__(:new, :Cancel)

      class Custom
        include TupleVariant
        include MessageDialogResult

        def initialize(label)
          hold(label)
        end

        def deconstruct
          @fields
        end

        def to_a
          deconstruct
        end

        def to_s
          Native.message_dialog_result_display([:Custom, *deconstruct])
        end

        def ==(other)
          other.instance_of?(self.class) && (_ = other).deconstruct == deconstruct
        end
      end

      def debug
        Native.message_dialog_result_debug(MessageDialogResult.__send__(:to_native, self))
      end

      def self.default
        Cancel
      end

      def self.to_native(result) # :nodoc:
        case result
        when Custom then [:Custom, *result.deconstruct]
        else [(_ = result).__send__(:name)]
        end
      end
      private_class_method :to_native

      def self.from_native(tuple) # :nodoc:
        name, custom = tuple
        custom ? Custom.new(String(custom)) : const_get(name.to_s, false)
      end
      private_class_method :from_native
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
