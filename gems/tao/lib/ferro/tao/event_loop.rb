# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0
#++

require_relative "control_flow"
require_relative "event"

module Ferro
  module Tao
    class EventLoopWindowTarget
      private_class_method :new

      def initialize(native_target) # :nodoc:
        @native_target = native_target
      end

      def debug
        @native_target.debug
      end

      private attr_reader :native_target # :nodoc:
    end

    class EventLoop < EventLoopWindowTarget
      def self.new
        loop = allocate
        loop.__send__(:initialize, Native.event_loop_new)
        loop
      end

      def self.default
        new
      end

      def initialize(native) # :nodoc:
        @native = native
        target = native.window_target
        @window_target = EventLoopWindowTarget.__send__(:new, target)
        super(target)
      end

      def run_return(&event_handler)
        raise ArgumentError, "run_return needs a block to handle the events" unless event_handler

        target = @window_target
        @native.run_return(lambda do |event, control_flow|
          answer = event_handler.call(Event.__send__(:from_native, event), target,
            ControlFlow.__send__(:from_native, control_flow))
          ControlFlow.__send__(:to_native, answer)
        end)
      end

      def run(&event_handler)
        raise ArgumentError, "run needs a block to handle the events" unless event_handler

        begin
          code = run_return(&event_handler)
        ensure
          @native.consume
        end
        exit(code)
      end

      def debug
        @native.debug
      end

      private def initialize_copy(_original)
        raise TypeError, "can't copy #{self.class}: tao's EventLoop is not Clone"
      end
    end

    class EventLoopBuilder
      def self.default
        new
      end

      def build
        EventLoop.new
      end
    end
  end
end
