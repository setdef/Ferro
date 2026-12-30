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
    end

    class EventLoop < EventLoopWindowTarget
      def self.new
        from_native(Native.event_loop_new)
      end

      def self.from_native(native) # :nodoc:
        loop = allocate
        loop.__send__(:initialize, native)
        loop
      end
      private_class_method :from_native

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

        Native.run_return(self, event_handler)
      end

      def run(&event_handler)
        raise ArgumentError, "run needs a block to handle the events" unless event_handler

        Native.run(self, event_handler)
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
