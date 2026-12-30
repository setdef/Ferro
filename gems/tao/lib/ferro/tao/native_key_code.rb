# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0
#++

require_relative "internal/variants"

module Ferro
  module Tao
    module NativeKeyCode
      require_relative "internal/native_key_code/value"

      Unidentified = Value.__send__(:new, :Unidentified)

      class Windows
        include Variants::Fields
        include NativeKeyCode

        def initialize(code)
          @debug = Native.native_key_code_debug(:Windows, code).freeze
          hold([code])
        end

        def deconstruct
          @fields
        end

        def to_a
          @fields
        end
      end

      class MacOS
        include Variants::Fields
        include NativeKeyCode

        def initialize(code)
          @debug = Native.native_key_code_debug(:MacOS, code).freeze
          hold([code])
        end

        def deconstruct
          @fields
        end

        def to_a
          @fields
        end
      end

      class Gtk
        include Variants::Fields
        include NativeKeyCode

        def initialize(code)
          @debug = Native.native_key_code_debug(:Gtk, code).freeze
          hold([code])
        end

        def deconstruct
          @fields
        end

        def to_a
          @fields
        end
      end

      class Android
        include Variants::Fields
        include NativeKeyCode

        def initialize(code)
          @debug = Native.native_key_code_debug(:Android, code).freeze
          hold([code])
        end

        def deconstruct
          @fields
        end

        def to_a
          @fields
        end
      end

      def debug
        @debug || @name.to_s
      end

      def ==(other)
        other.instance_of?(self.class) && other.debug == debug
      end

      alias eql? ==

      def hash
        [NativeKeyCode, debug].hash
      end

      def dup
        self
      end

      def clone(freeze: nil)
        raise ArgumentError, "can't unfreeze #{self.class}" if freeze == false

        self
      end

      def self.from_native(raw) # :nodoc:
        case raw
        in :Unidentified then Unidentified
        in [:Windows, Integer => code] then Windows.new(code)
        in [:MacOS, Integer => code] then MacOS.new(code)
        in [:Gtk, Integer => code] then Gtk.new(code)
        in [:Android, Integer => code] then Android.new(code)
        else raise ArgumentError, "no NativeKeyCode #{raw.inspect}"
        end
      end

      def self.to_native(code) # :nodoc:
        case code
        when Value then [code.__send__(:name)]
        when Windows then [:Windows, *code.deconstruct]
        when MacOS then [:MacOS, *code.deconstruct]
        when Gtk then [:Gtk, *code.deconstruct]
        when Android then [:Android, *code.deconstruct]
        else raise Variants.refusal(code, self)
        end
      end
      private_class_method :from_native, :to_native
    end
  end
end
