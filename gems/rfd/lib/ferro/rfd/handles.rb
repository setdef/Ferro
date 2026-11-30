# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT
#++

require "ferro/rfd/ferro_rfd"

module Ferro
  module Rfd
    class Win32WindowHandle < Data.define(:hwnd, :hinstance)
      def initialize(hwnd:, hinstance: nil) # steep:ignore MethodParameterMismatch
        # Steep checks this against Data's own initialize; sig/ declares
        # the shape as self.new, as AGENTS.md asks of Data classes.
        super
      end

      def debug
        Native.window_handle_debug(Rfd.__send__(:native_window, self))
      end
    end

    class XlibWindowHandle < Data.define(:window, :visual_id)
      def initialize(window:, visual_id: 0) # steep:ignore MethodParameterMismatch
        # Steep checks this against Data's own initialize; sig/ declares
        # the shape as self.new, as AGENTS.md asks of Data classes.
        super
      end

      def debug
        Native.window_handle_debug(Rfd.__send__(:native_window, self))
      end
    end

    class XcbWindowHandle < Data.define(:window, :visual_id)
      def initialize(window:, visual_id: nil) # steep:ignore MethodParameterMismatch
        # Steep checks this against Data's own initialize; sig/ declares
        # the shape as self.new, as AGENTS.md asks of Data classes.
        super
      end

      def debug
        Native.window_handle_debug(Rfd.__send__(:native_window, self))
      end
    end

    class WindowsDisplayHandle < Data.define
      def debug
        Native.display_handle_debug(Rfd.__send__(:native_display, self))
      end
    end

    class XlibDisplayHandle < Data.define(:display, :screen)
      def debug
        Native.display_handle_debug(Rfd.__send__(:native_display, self))
      end
    end

    class XcbDisplayHandle < Data.define(:connection, :screen)
      def debug
        Native.display_handle_debug(Rfd.__send__(:native_display, self))
      end
    end

    class WaylandWindowHandle < Data.define(:surface)
      def debug
        Native.window_handle_debug(Rfd.__send__(:native_window, self))
      end
    end

    class WaylandDisplayHandle < Data.define(:display)
      def debug
        Native.display_handle_debug(Rfd.__send__(:native_display, self))
      end
    end

    class AppKitWindowHandle < Data.define(:window_number)
    end

    class AppKitDisplayHandle < Data.define
      def debug
        Native.display_handle_debug(Rfd.__send__(:native_display, self))
      end
    end

    HANDLE_KINDS = %w[
      Win32WindowHandle
      XlibWindowHandle
      XcbWindowHandle
      WaylandWindowHandle
      AppKitWindowHandle
      WindowsDisplayHandle
      XlibDisplayHandle
      XcbDisplayHandle
      WaylandDisplayHandle
      AppKitDisplayHandle
    ].freeze
    private_constant :HANDLE_KINDS

    KERNEL_CLASS = Kernel.instance_method(:class)
    private_constant :KERNEL_CLASS

    def self.class_of(handle) # :nodoc:
      KERNEL_CLASS.bind_call(handle)
    end
    private_class_method :class_of

    def self.handle_kind(handle) # :nodoc:
      class_of(handle).ancestors.each do |ancestor|
        kind = ancestor.name&.split("::")&.last
        return kind if kind && HANDLE_KINDS.include?(kind)
      end
      nil
    end
    private_class_method :handle_kind

    def self.native_window(handle) # :nodoc:
      # @type var fields: _HandleFields
      fields = _ = handle
      case handle_kind(handle)
      when "Win32WindowHandle" then [:Win32, fields.hwnd, fields.hinstance] #: native_window
      when "XlibWindowHandle" then [:Xlib, fields.window, _ = fields.visual_id] #: native_window
      when "XcbWindowHandle" then [:Xcb, fields.window, fields.visual_id] #: native_window
      when "WaylandWindowHandle" then [:Wayland, fields.surface] #: native_window
      when "AppKitWindowHandle" then [:AppKit, fields.window_number] #: native_window
      else raise TypeError, "wrong argument type #{class_of(handle)} (expected a window handle)"
      end
    end
    private_class_method :native_window

    def self.native_display(handle) # :nodoc:
      # @type var fields: _HandleFields
      fields = _ = handle
      case handle_kind(handle)
      when "WindowsDisplayHandle" then [:Windows] #: native_display
      when "XlibDisplayHandle" then [:Xlib, fields.display, fields.screen] #: native_display
      when "XcbDisplayHandle" then [:Xcb, fields.connection, fields.screen] #: native_display
      when "WaylandDisplayHandle" then [:Wayland, _ = fields.display] #: native_display
      when "AppKitDisplayHandle" then [:AppKit] #: native_display
      else raise TypeError, "wrong argument type #{class_of(handle)} (expected a display handle)"
      end
    end
    private_class_method :native_display

    def self.parent_pair(parent) # :nodoc:
      window_handle = parent.window_handle
      display_handle = parent.display_handle
      window = case window_handle
      when nil then nil
      else native_window(window_handle)
      end
      display = case display_handle
      when nil then nil
      else native_display(display_handle)
      end
      # @type var pair: native_parent
      pair = [window, display]
      Native.check_parent(pair)
      pair.freeze
    end
    private_class_method :parent_pair
  end
end
