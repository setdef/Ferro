# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0
#++

require_relative "dpi"
require_relative "event_loop"
require_relative "handle_error"
require_relative "os_error"
require_relative "window_id"

module Ferro
  module Tao
    class WindowBuilder
      def self.default
        new
      end

      def initialize
        steps = [] #: Array[step]
        @steps = steps.freeze
      end

      def with_title(title)
        raise TypeError, "no implicit conversion of #{title.class} into String" unless title.is_a?(String)

        record(:with_title, title.dup.freeze)
      end

      def with_visible(visible)
        raise TypeError, "wrong argument type #{visible.class} (expected true or false)" unless [true, false].include?(visible)

        record(:with_visible, visible)
      end

      def with_inner_size(size)
        record(:with_inner_size, Dpi::Size.__send__(:tagged, size).freeze)
      end

      def build(window_target, &scope)
        unless window_target.is_a?(EventLoopWindowTarget)
          raise TypeError, "wrong argument type #{window_target.class} (expected Ferro::Tao::EventLoopWindowTarget)"
        end

        Window.__send__(:built, Native.window_build(window_target.__send__(:native_target), @steps), &scope)
      end

      def debug
        Native.window_builder_debug(@steps)
      end

      private def record(name, argument)
        @steps = [*@steps, [name, argument].freeze].freeze
        self
      end
    end

    class Window
      def self.new(window_target, &scope)
        builder = WindowBuilder.new
        scope ? builder.build(window_target, &scope) : builder.build(window_target)
      end

      def self.built(answer, &scope) # :nodoc:
        status, native, debug = answer
        raise OsError.__send__(:new, native, debug) unless status == :Ok

        window = allocate
        window.__send__(:initialize, native)
        return window unless scope

        begin
          yield window
        ensure
          window.drop
        end
      end
      private_class_method :built

      def initialize(native) # :nodoc:
        @native = native
      end

      def id
        WindowId.__send__(:new, @native.id)
      end

      def scale_factor
        @native.scale_factor
      end

      def request_redraw
        @native.request_redraw
        nil
      end

      def inner_size
        width, height = @native.inner_size
        Dpi::PhysicalSize.new(width, height)
      end

      def title
        @native.title
      end

      def set_title(title)
        raise TypeError, "no implicit conversion of #{title.class} into String" unless title.is_a?(String)

        @native.set_title(title)
        nil
      end

      def set_visible(visible)
        raise TypeError, "wrong argument type #{visible.class} (expected true or false)" unless [true, false].include?(visible)

        @native.set_visible(visible)
        nil
      end

      def is_visible
        @native.is_visible
      end

      def window_handle
        handle_from(@native.window_handle, "WindowHandle") #: Win32WindowHandle | AppKitWindowHandle
      end

      def display_handle
        handle_from(@native.display_handle, "DisplayHandle") #: WindowsDisplayHandle | AppKitDisplayHandle
      end

      def drop
        @native.drop
        nil
      end

      def debug
        @native.debug
      end

      private def handle_from(answer, suffix)
        status, first, *rest = answer
        raise HandleError.__send__(:answered, first, rest.first) unless status == :Ok

        Tao.const_get(:"#{first}#{suffix}").new(*rest)
      end

      private def initialize_copy(_original)
        raise TypeError, "can't copy #{self.class}: tao's Window is not Clone"
      end
    end
  end
end
