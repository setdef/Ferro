# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0
#++

require_relative "internal/variants"
require_relative "start_cause"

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

      def debug
        @name.to_s
      end

      def self.from_native(raw) # :nodoc:
        name, cause, flag = raw
        case name
        when :NewEvents then NewEvents.new(StartCause.__send__(:from_native, cause || raise(ArgumentError, "no cause")))
        when :UserEvent then UserEvent.new(nil)
        when :MainEventsCleared then MainEventsCleared
        when :RedrawEventsCleared then RedrawEventsCleared
        when :LoopDestroyed then LoopDestroyed
        when :Reopen then Reopen.__send__(:new, flag)
        else raise ArgumentError, "no Event variant #{name}"
        end
      end
      private_class_method :from_native
    end
  end
end
