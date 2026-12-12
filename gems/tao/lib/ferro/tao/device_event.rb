# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0
#++

require_relative "internal/variants"
require_relative "element_state"

module Ferro
  module Tao
    module DeviceEvent
      require_relative "internal/device_event/value"
      require_relative "internal/device_event/record"

      Added = Value.__send__(:new, :Added)

      Removed = Value.__send__(:new, :Removed)

      class MouseMotion
        include Record

        def delta
          x, y = @fields.fetch(:delta)
          [x, y]
        end
      end

      class Motion
        include Record

        def axis
          @fields.fetch(:axis)
        end

        def value
          @fields.fetch(:value)
        end
      end

      class Button
        include Record

        def button
          @fields.fetch(:button)
        end

        def state
          @fields.fetch(:state)
        end
      end

      class Text
        include Record

        def codepoint
          @fields.fetch(:codepoint)
        end
      end

      def debug
        @debug || @name.to_s
      end

      def self.from_native(raw) # :nodoc:
        name, first, second, number, state, text, debug = raw
        debug = debug.freeze
        case name
        when :Added then Added
        when :Removed then Removed
        when :MouseMotion then MouseMotion.__send__(:new, { delta: [first, second].freeze }, debug)
        when :Motion then Motion.__send__(:new, { axis: number, value: first }, debug)
        when :Button then Button.__send__(:new, { button: number, state: ElementState.__send__(:from_native, state) }, debug)
        when :Text then Text.__send__(:new, { codepoint: text.to_s.freeze }, debug)
        else raise ArgumentError, "no DeviceEvent variant #{name}"
        end
      end
      private_class_method :from_native
    end
  end
end
