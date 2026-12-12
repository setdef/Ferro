# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0
#++

module Ferro
  module Tao
    class DeviceId
      include Comparable

      private_class_method :new

      def self.dummy
        new(Native.device_id_dummy)
      end

      def initialize(native) # :nodoc:
        @native = native
        freeze
      end

      def <=>(other)
        @native.cmp(other.native) if other.is_a?(DeviceId)
      end

      def ==(other)
        other.is_a?(DeviceId) && @native.eql(other.native)
      end

      alias eql? ==

      def hash
        @native.hash
      end

      def max(other)
        @native.cmp(comparable(other).native).positive? ? self : other
      end

      def min(other)
        @native.cmp(comparable(other).native).positive? ? other : self
      end

      def dup
        self
      end

      def clone(freeze: nil)
        raise ArgumentError, "can't unfreeze #{self.class}" if freeze == false

        self
      end

      def debug
        @native.debug
      end

      protected attr_reader :native # :nodoc:

      private def comparable(other)
        raise TypeError, "wrong argument type #{other.class} (expected Ferro::Tao::DeviceId)" unless other.is_a?(DeviceId)

        other
      end
    end
  end
end
