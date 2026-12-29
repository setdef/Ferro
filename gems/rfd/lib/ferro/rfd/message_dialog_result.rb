# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "ferro/rfd/ferro_rfd"
require_relative "internal/tuple_variant"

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
      require_relative "internal/message_dialog_result/value"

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
      end

      def debug
        Native.message_dialog_result_debug(MessageDialogResult.__send__(:to_native, self))
      end

      def to_s
        Native.message_dialog_result_display(MessageDialogResult.__send__(:to_native, self))
      end

      def ==(other)
        other.instance_of?(self.class) &&
          MessageDialogResult.__send__(:to_native, other) == MessageDialogResult.__send__(:to_native, self)
      end

      def self.default
        Cancel
      end

      def self.to_native(result) # :nodoc:
        case result
        when Custom then [:Custom, *result.deconstruct]
        when Value then [result.__send__(:name)]
        else raise TypeError, "wrong argument type #{result.class} (expected #{self})"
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
