# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0
#++

require_relative "internal/variants"
require_relative "device_id"
require_relative "dpi"

module Ferro
  module Tao
    module WindowEvent
      require_relative "internal/window_event/value"

      CloseRequested = Value.__send__(:new, :CloseRequested)

      Destroyed = Value.__send__(:new, :Destroyed)

      Started = Value.__send__(:new, :Started)

      Suspended = Value.__send__(:new, :Suspended)

      Resumed = Value.__send__(:new, :Resumed)

      Stopped = Value.__send__(:new, :Stopped)

      HoveredFileCancelled = Value.__send__(:new, :HoveredFileCancelled)

      DecorationsClick = Value.__send__(:new, :DecorationsClick)

      class Resized
        include Variants::Fields
        include WindowEvent

        def initialize(size)
          unless size.is_a?(Dpi::PhysicalSize) && size.width.is_a?(Integer)
            raise TypeError, "wrong argument type #{size.class} (expected a Ferro::Tao::Dpi::PhysicalSize of Integers)"
          end

          hold([size])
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
          "Resized(#{@fields.first.debug})"
        end
      end

      class Moved
        include Variants::Fields
        include WindowEvent

        def initialize(position)
          unless position.is_a?(Dpi::PhysicalPosition) && position.x.is_a?(Integer)
            raise TypeError,
              "wrong argument type #{position.class} (expected a Ferro::Tao::Dpi::PhysicalPosition of Integers)"
          end

          hold([position])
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
          "Moved(#{@fields.first.debug})"
        end
      end

      class Focused
        include Variants::Fields
        include WindowEvent

        def initialize(focused)
          unless [true, false].include?(focused)
            raise TypeError, "wrong argument type #{focused.class} (expected true or false)"
          end

          hold([focused])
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
          "Focused(#{@fields.first})"
        end
      end

      class CursorEntered
        include Variants::Fields
        include WindowEvent

        def initialize(device_id:)
          unless device_id.is_a?(DeviceId)
            raise TypeError, "wrong argument type #{device_id.class} (expected Ferro::Tao::DeviceId)"
          end

          hold({ device_id: })
        end

        def device_id
          @fields.fetch(:device_id)
        end

        def deconstruct_keys(keys)
          keys ? @fields.slice(*keys) : @fields
        end

        def ==(other)
          other.instance_of?(self.class) && other.deconstruct_keys(nil) == @fields
        end

        def debug
          "CursorEntered { device_id: #{device_id.debug} }"
        end
      end

      class CursorLeft
        include Variants::Fields
        include WindowEvent

        def initialize(device_id:)
          unless device_id.is_a?(DeviceId)
            raise TypeError, "wrong argument type #{device_id.class} (expected Ferro::Tao::DeviceId)"
          end

          hold({ device_id: })
        end

        def device_id
          @fields.fetch(:device_id)
        end

        def deconstruct_keys(keys)
          keys ? @fields.slice(*keys) : @fields
        end

        def ==(other)
          other.instance_of?(self.class) && other.deconstruct_keys(nil) == @fields
        end

        def debug
          "CursorLeft { device_id: #{device_id.debug} }"
        end
      end

      UNITS = {
        CloseRequested: CloseRequested,
        Destroyed: Destroyed,
        Started: Started,
        Suspended: Suspended,
        Resumed: Resumed,
        Stopped: Stopped,
        HoveredFileCancelled: HoveredFileCancelled,
        DecorationsClick: DecorationsClick,
      }.freeze
      private_constant :UNITS

      def debug
        @name.to_s
      end

      def self.from_native(raw) # :nodoc:
        name, first, second, flag, device = raw
        case name
        when :Resized then Resized.new(Dpi::PhysicalSize.new(first, second))
        when :Moved then Moved.new(Dpi::PhysicalPosition.new(first, second))
        when :Focused then Focused.new(flag)
        when :CursorEntered then CursorEntered.new(device_id: DeviceId.__send__(:new, device))
        when :CursorLeft then CursorLeft.new(device_id: DeviceId.__send__(:new, device))
        else UNITS.fetch(name) { raise ArgumentError, "no WindowEvent variant #{name}" }
        end
      end
      private_class_method :from_native
    end
  end
end
