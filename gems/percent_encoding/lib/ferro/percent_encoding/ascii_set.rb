# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

module Ferro
  module PercentEncoding
    class AsciiSet
      private_class_method :new, :allocate

      def add(byte)
        Native.ascii_set_add(self, byte)
      end

      def remove(byte)
        Native.ascii_set_remove(self, byte)
      end

      def union(other)
        Native.ascii_set_union(self, other)
      end

      def complement
        Native.ascii_set_complement(self)
      end

      def +(other)
        Native.ascii_set_add_op(self, other)
      end

      def !
        Native.ascii_set_not(self)
      end

      def ==(other)
        other.is_a?(AsciiSet) && Native.ascii_set_equal(self, other)
      end

      def debug
        Native.ascii_set_debug(self)
      end

      private def initialize_copy(_source)
        raise TypeError, "can't copy #{self.class}: percent-encoding's AsciiSet is neither Copy nor Clone"
      end
    end
  end
end
