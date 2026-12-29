# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0 OR MIT
#++

module Ferro
  module GlobalHotkey
    module TupleVariant # :nodoc:
      def initialize(field)
        @field = check(field)
        super(Native.error_display(self))
      end

      def deconstruct
        [@field]
      end

      def to_a
        deconstruct
      end

      def debug
        Native.error_debug(self)
      end

      private def std_answers
        Native.error_std(self)
      end

      private def check(field)
        text = String.try_convert(field)
        raise TypeError, "no implicit conversion of #{field.class} into String" unless text

        -text
      end
    end

    private_constant :TupleVariant

    def self.variant_path(error) # :nodoc:
      prefix = "#{GlobalHotkey}::"
      ancestor = error.class.ancestors.find { |klass| klass.is_a?(Class) && klass.name&.start_with?(prefix) }
      raise TypeError, "#{error.class} is no error type of #{GlobalHotkey}" unless ancestor

      (ancestor.name || "").delete_prefix(prefix)
    end
    private_class_method :variant_path
  end
end
