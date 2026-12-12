# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0
#++

require_relative "internal/variants"
require_relative "start_cause"
require_relative "device_id"
require_relative "device_event"
require_relative "window_id"
require_relative "window_event"

module Ferro
  module Tao
    module Event
      require_relative "internal/event/value"

      MainEventsCleared = Value.__send__(:new, :MainEventsCleared)

      RedrawEventsCleared = Value.__send__(:new, :RedrawEventsCleared)

      LoopDestroyed = Value.__send__(:new, :LoopDestroyed)

      class NewEvents
        include Variants::Fields
        include Event

        def initialize(start_cause)
          unless start_cause.is_a?(StartCause)
            raise TypeError, "wrong argument type #{start_cause.class} (expected Ferro::Tao::StartCause)"
          end

          hold([start_cause])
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
          "NewEvents(#{@fields.first.debug})"
        end
      end

      class UserEvent
        include Variants::Fields
        include Event

        def initialize(event)
          raise TypeError, "wrong argument type #{event.class} (expected NilClass)" unless event.nil?

          hold([event])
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
          "UserEvent(())"
        end
      end

      class Reopen
        include Variants::Fields
        include Event

        private_class_method :new

        def initialize(has_visible_windows) # :nodoc:
          hold({ has_visible_windows: })
        end

        def has_visible_windows
          @fields.fetch(:has_visible_windows)
        end

        def deconstruct_keys(keys)
          keys ? @fields.slice(*keys) : @fields
        end

        def ==(other)
          other.instance_of?(self.class) && other.deconstruct_keys(nil) == @fields
        end

        def debug
          "Reopen { has_visible_windows: #{has_visible_windows} }"
        end
      end

      class DeviceEvent
        include Variants::Fields
        include Event

        private_class_method :new

        def initialize(device_id, event, debug) # :nodoc:
          @debug = debug
          hold({ device_id:, event: })
        end

        def device_id
          @fields.fetch(:device_id)
        end

        def event
          @fields.fetch(:event)
        end

        def deconstruct_keys(keys)
          keys ? @fields.slice(*keys) : @fields
        end

        def ==(other)
          other.instance_of?(self.class) && other.deconstruct_keys(nil) == @fields
        end
      end

      class WindowEvent
        include Variants::Fields
        include Event

        private_class_method :new

        def initialize(window_id, event, debug) # :nodoc:
          @debug = debug
          hold({ window_id:, event: })
        end

        def window_id
          @fields.fetch(:window_id)
        end

        def event
          @fields.fetch(:event)
        end

        def deconstruct_keys(keys)
          keys ? @fields.slice(*keys) : @fields
        end

        def ==(other)
          other.instance_of?(self.class) && other.deconstruct_keys(nil) == @fields
        end
      end

      class RedrawRequested
        include Variants::Fields
        include Event

        def initialize(window_id)
          unless window_id.is_a?(WindowId)
            raise TypeError, "wrong argument type #{window_id.class} (expected Ferro::Tao::WindowId)"
          end

          hold([window_id])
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
          "RedrawRequested(#{@fields.first.debug})"
        end
      end

      def debug
        @debug || @name.to_s
      end

      def self.from_native(raw) # :nodoc:
        name, cause, flag, device, window = raw
        case name
        when :NewEvents then NewEvents.new(StartCause.__send__(:from_native, cause || raise(ArgumentError, "no cause")))
        when :UserEvent then UserEvent.new(nil)
        when :MainEventsCleared then MainEventsCleared
        when :RedrawEventsCleared then RedrawEventsCleared
        when :LoopDestroyed then LoopDestroyed
        when :Reopen then Reopen.__send__(:new, flag)
        when :DeviceEvent then device_event(device || raise(ArgumentError, "no device"))
        when :WindowEvent then window_event(window || raise(ArgumentError, "no window"))
        when :RedrawRequested then RedrawRequested.new(WindowId.__send__(:new, (window || raise(ArgumentError, "no window")).first))
        else raise ArgumentError, "no Event variant #{name}"
        end
      end

      def self.device_event(raw) # :nodoc:
        native_id, event, debug = raw
        DeviceEvent.__send__(:new, DeviceId.__send__(:new, native_id), Tao::DeviceEvent.__send__(:from_native, event),
          debug.freeze)
      end

      def self.window_event(raw) # :nodoc:
        native_id, event, debug = raw
        WindowEvent.__send__(:new, WindowId.__send__(:new, native_id),
          Tao::WindowEvent.__send__(:from_native, event || raise(ArgumentError, "no event")), debug.freeze)
      end
      private_class_method :from_native, :device_event, :window_event
    end
  end
end
