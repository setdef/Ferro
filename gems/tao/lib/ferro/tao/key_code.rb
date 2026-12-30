# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0
#++

require_relative "internal/variants"
require_relative "native_key_code"

module Ferro
  module Tao
    module KeyCode
      require_relative "internal/key_code/value"
      require_relative "key_code/variants"

      class Unidentified
        include Variants::Fields
        include KeyCode

        def initialize(native_key_code)
          unless native_key_code.is_a?(NativeKeyCode)
            raise TypeError, "wrong argument type #{native_key_code.class} (expected Ferro::Tao::NativeKeyCode)"
          end

          hold([native_key_code])
        end

        def deconstruct
          @fields
        end

        def to_a
          @fields
        end

        def debug
          "Unidentified(#{@fields.first.debug})"
        end

        def to_s
          '"Unidentified"'
        end
      end

      def debug
        @name.to_s
      end

      def to_s
        debug
      end

      def ==(other)
        other.instance_of?(self.class) && other.debug == debug
      end

      alias eql? ==

      def hash
        [KeyCode, debug].hash
      end

      def dup
        self
      end

      def clone(freeze: nil)
        raise ArgumentError, "can't unfreeze #{self.class}" if freeze == false

        self
      end

      def self.from_str(string)
        from_native(Native.key_code_from_str(string))
      end

      def self.from_scancode(scancode)
        from_native(Native.key_code_from_scancode(scancode))
      end

      def self.from_native(raw) # :nodoc:
        if raw.is_a?(Array) && raw.first == :Unidentified
          return Unidentified.new(NativeKeyCode.__send__(:from_native, raw.fetch(1)))
        end

        code = const_get(raw, false) if raw.is_a?(Symbol) && const_defined?(raw, false)
        code.instance_of?(Value) ? code : raise(ArgumentError, "no KeyCode #{raw.inspect}")
      end

      def self.to_native(code) # :nodoc:
        case code
        when Value then [code.__send__(:name)]
        when Unidentified then [:Unidentified, *code.deconstruct]
        else raise Variants.refusal(code, self)
        end
      end
      private_class_method :from_native, :to_native
    end
  end
end
