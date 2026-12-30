# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0
#++

require_relative "internal/variants"
require_relative "element_state"
require_relative "raw_key_event"
require_relative "mouse_scroll_delta"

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

      class MouseWheel
        include Record

        def delta
          @fields.fetch(:delta)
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

      class Key
        include Variants::Fields
        include DeviceEvent

        def initialize(raw_key_event)
          unless raw_key_event.is_a?(RawKeyEvent)
            raise TypeError, "wrong argument type #{raw_key_event.class} (expected Ferro::Tao::RawKeyEvent)"
          end

          hold([raw_key_event])
        end

        def deconstruct
          @fields
        end

        def to_a
          @fields
        end

        def ==(other)
          other.instance_of?(self.class) && other.deconstruct == @fields
        end

        def debug
          "Key(#{@fields.first.debug})"
        end
      end

      def debug
        @debug || @name.to_s
      end

      def self.from_native(raw) # :nodoc:
        name, first, second, number, state, text, key, debug, delta, kept = raw
        debug = debug.freeze
        case name
        when :Added then Added
        when :Removed then Removed
        when :MouseMotion then MouseMotion.__send__(:new, { delta: [first, second].freeze }, debug, kept)
        when :MouseWheel then MouseWheel.__send__(:new, { delta: MouseScrollDelta.__send__(:from_native, delta) }, debug, kept)
        when :Motion then Motion.__send__(:new, { axis: number, value: first }, debug, kept)
        when :Button then Button.__send__(:new, { button: number, state: ElementState.__send__(:from_native, state) }, debug, kept)
        when :Text then Text.__send__(:new, { codepoint: text.to_s.freeze }, debug, kept)
        when :Key then Key.new(raw_key_event(key || raise(ArgumentError, "no key")))
        else raise ArgumentError, "no DeviceEvent variant #{name}"
        end
      end

      def self.raw_key_event(raw) # :nodoc:
        code, state = raw
        RawKeyEvent.new(KeyCode.__send__(:from_native, code), ElementState.__send__(:from_native, state))
      end

      def self.to_native(event) # :nodoc:
        case event
        when Value then [event.__send__(:name)]
        when Key then [:Key, *event.deconstruct]
        when MouseMotion, MouseWheel, Motion, Button, Text then [:Kept, event.__send__(:kept)]
        else raise Variants.refusal(event, self)
        end
      end
      private_class_method :from_native, :raw_key_event, :to_native
    end
  end
end
