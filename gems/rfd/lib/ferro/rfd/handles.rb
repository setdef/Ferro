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

    class UiKitWindowHandle < Data.define(:ui_view, :ui_view_controller)
      def initialize(ui_view:, ui_view_controller: nil) # steep:ignore MethodParameterMismatch
        # Steep checks this against Data's own initialize; sig/ declares
        # the shape as self.new, as AGENTS.md asks of Data classes.
        super
      end

      def debug
        Native.window_handle_debug(Rfd.__send__(:native_window, self))
      end
    end

    class UiKitDisplayHandle < Data.define
      def debug
        Native.display_handle_debug(Rfd.__send__(:native_display, self))
      end
    end

    class OrbitalWindowHandle < Data.define(:window)
      def debug
        Native.window_handle_debug(Rfd.__send__(:native_window, self))
      end
    end

    class OrbitalDisplayHandle < Data.define
      def debug
        Native.display_handle_debug(Rfd.__send__(:native_display, self))
      end
    end

    class OhosNdkWindowHandle < Data.define(:native_window)
      def debug
        Native.window_handle_debug(Rfd.__send__(:native_window, self))
      end
    end

    class OhosDisplayHandle < Data.define
      def debug
        Native.display_handle_debug(Rfd.__send__(:native_display, self))
      end
    end

    class DrmWindowHandle < Data.define(:plane)
      def debug
        Native.window_handle_debug(Rfd.__send__(:native_window, self))
      end
    end

    class DrmDisplayHandle < Data.define(:fd)
      def debug
        Native.display_handle_debug(Rfd.__send__(:native_display, self))
      end
    end

    class GbmWindowHandle < Data.define(:gbm_surface)
      def debug
        Native.window_handle_debug(Rfd.__send__(:native_window, self))
      end
    end

    class GbmDisplayHandle < Data.define(:gbm_device)
      def debug
        Native.display_handle_debug(Rfd.__send__(:native_display, self))
      end
    end

    class WinRtWindowHandle < Data.define(:core_window)
      def debug
        Native.window_handle_debug(Rfd.__send__(:native_window, self))
      end
    end

    class WebWindowHandle < Data.define(:id)
      def debug
        Native.window_handle_debug(Rfd.__send__(:native_window, self))
      end
    end

    class WebCanvasWindowHandle < Data.define(:obj)
      def debug
        Native.window_handle_debug(Rfd.__send__(:native_window, self))
      end
    end

    class WebOffscreenCanvasWindowHandle < Data.define(:obj)
      def debug
        Native.window_handle_debug(Rfd.__send__(:native_window, self))
      end
    end

    class WebDisplayHandle < Data.define
      def debug
        Native.display_handle_debug(Rfd.__send__(:native_display, self))
      end
    end

    class AndroidNdkWindowHandle < Data.define(:a_native_window)
      def debug
        Native.window_handle_debug(Rfd.__send__(:native_window, self))
      end
    end

    class AndroidDisplayHandle < Data.define
      def debug
        Native.display_handle_debug(Rfd.__send__(:native_display, self))
      end
    end

    class HaikuWindowHandle < Data.define(:b_window, :b_direct_window)
      def initialize(b_window:, b_direct_window: nil) # steep:ignore MethodParameterMismatch
        # Steep checks this against Data's own initialize; sig/ declares
        # the shape as self.new, as AGENTS.md asks of Data classes.
        super
      end

      def debug
        Native.window_handle_debug(Rfd.__send__(:native_window, self))
      end
    end

    class HaikuDisplayHandle < Data.define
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
      UiKitWindowHandle
      OrbitalWindowHandle
      OhosNdkWindowHandle
      DrmWindowHandle
      GbmWindowHandle
      WinRtWindowHandle
      WebWindowHandle
      WebCanvasWindowHandle
      WebOffscreenCanvasWindowHandle
      AndroidNdkWindowHandle
      HaikuWindowHandle
      UiKitDisplayHandle
      OrbitalDisplayHandle
      OhosDisplayHandle
      DrmDisplayHandle
      GbmDisplayHandle
      WebDisplayHandle
      AndroidDisplayHandle
      HaikuDisplayHandle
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
      when "UiKitWindowHandle" then [:UiKit, fields.ui_view, fields.ui_view_controller] #: native_window
      when "OrbitalWindowHandle" then [:Orbital, fields.window] #: native_window
      when "OhosNdkWindowHandle" then [:OhosNdk, fields.native_window] #: native_window
      when "DrmWindowHandle" then [:Drm, fields.plane] #: native_window
      when "GbmWindowHandle" then [:Gbm, fields.gbm_surface] #: native_window
      when "WinRtWindowHandle" then [:WinRt, fields.core_window] #: native_window
      when "WebWindowHandle" then [:Web, fields.id] #: native_window
      when "WebCanvasWindowHandle" then [:WebCanvas, fields.obj] #: native_window
      when "WebOffscreenCanvasWindowHandle" then [:WebOffscreenCanvas, fields.obj] #: native_window
      when "AndroidNdkWindowHandle" then [:AndroidNdk, fields.a_native_window] #: native_window
      when "HaikuWindowHandle" then [:Haiku, fields.b_window, fields.b_direct_window] #: native_window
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
      when "UiKitDisplayHandle" then [:UiKit] #: native_display
      when "OrbitalDisplayHandle" then [:Orbital] #: native_display
      when "OhosDisplayHandle" then [:Ohos] #: native_display
      when "DrmDisplayHandle" then [:Drm, fields.fd] #: native_display
      when "GbmDisplayHandle" then [:Gbm, fields.gbm_device] #: native_display
      when "WebDisplayHandle" then [:Web] #: native_display
      when "AndroidDisplayHandle" then [:Android] #: native_display
      when "HaikuDisplayHandle" then [:Haiku] #: native_display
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
