# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0 OR Zlib
#++

require "ferro/raw_window_handle/ferro_raw_window_handle"
require_relative "internal/checked"

module Ferro
  module RawWindowHandle
    class Win32WindowHandle < Data.define(:hwnd, :hinstance)
      include CheckedWindowStruct

      def initialize(hwnd:, hinstance: nil) # steep:ignore MethodParameterMismatch
        # Steep checks this against Data's own initialize; sig/ declares
        # the shape as self.new.
        super
      end

      def debug
        Native.window_struct_debug(self)
      end
    end

    class XlibWindowHandle < Data.define(:window, :visual_id)
      include CheckedWindowStruct

      def initialize(window:, visual_id: 0) # steep:ignore MethodParameterMismatch
        # Steep checks this against Data's own initialize; sig/ declares
        # the shape as self.new.
        super
      end

      def debug
        Native.window_struct_debug(self)
      end
    end

    class XcbWindowHandle < Data.define(:window, :visual_id)
      include CheckedWindowStruct

      def initialize(window:, visual_id: nil) # steep:ignore MethodParameterMismatch
        # Steep checks this against Data's own initialize; sig/ declares
        # the shape as self.new.
        super
      end

      def debug
        Native.window_struct_debug(self)
      end
    end

    class WaylandWindowHandle < Data.define(:surface)
      include CheckedWindowStruct

      def debug
        Native.window_struct_debug(self)
      end
    end

    class AppKitWindowHandle < Data.define(:window_number)
      include CheckedWindowStruct

      if PLATFORM == :macos
        def debug
          Native.window_struct_debug(self)
        end
      end
    end

    class UiKitWindowHandle < Data.define(:ui_view, :ui_view_controller)
      include CheckedWindowStruct

      def initialize(ui_view:, ui_view_controller: nil) # steep:ignore MethodParameterMismatch
        # Steep checks this against Data's own initialize; sig/ declares
        # the shape as self.new.
        super
      end

      def debug
        Native.window_struct_debug(self)
      end
    end

    class OrbitalWindowHandle < Data.define(:window)
      include CheckedWindowStruct

      def debug
        Native.window_struct_debug(self)
      end
    end

    class OhosNdkWindowHandle < Data.define(:native_window)
      include CheckedWindowStruct

      def debug
        Native.window_struct_debug(self)
      end
    end

    class DrmWindowHandle < Data.define(:plane)
      include CheckedWindowStruct

      def debug
        Native.window_struct_debug(self)
      end
    end

    class GbmWindowHandle < Data.define(:gbm_surface)
      include CheckedWindowStruct

      def debug
        Native.window_struct_debug(self)
      end
    end

    class WinRtWindowHandle < Data.define(:core_window)
      include CheckedWindowStruct

      def debug
        Native.window_struct_debug(self)
      end
    end

    class WebWindowHandle < Data.define(:id)
      include CheckedWindowStruct

      def debug
        Native.window_struct_debug(self)
      end
    end

    class WebCanvasWindowHandle < Data.define(:obj)
      include CheckedWindowStruct

      def debug
        Native.window_struct_debug(self)
      end
    end

    class WebOffscreenCanvasWindowHandle < Data.define(:obj)
      include CheckedWindowStruct

      def debug
        Native.window_struct_debug(self)
      end
    end

    class AndroidNdkWindowHandle < Data.define(:a_native_window)
      include CheckedWindowStruct

      def debug
        Native.window_struct_debug(self)
      end
    end

    class HaikuWindowHandle < Data.define(:b_window, :b_direct_window)
      include CheckedWindowStruct

      def initialize(b_window:, b_direct_window: nil) # steep:ignore MethodParameterMismatch
        # Steep checks this against Data's own initialize; sig/ declares
        # the shape as self.new.
        super
      end

      def debug
        Native.window_struct_debug(self)
      end
    end

    class WindowsDisplayHandle < Data.define
      def debug
        Native.display_struct_debug(self)
      end
    end

    class XlibDisplayHandle < Data.define(:display, :screen)
      include CheckedDisplayStruct

      def debug
        Native.display_struct_debug(self)
      end
    end

    class XcbDisplayHandle < Data.define(:connection, :screen)
      include CheckedDisplayStruct

      def debug
        Native.display_struct_debug(self)
      end
    end

    class WaylandDisplayHandle < Data.define(:display)
      include CheckedDisplayStruct

      def debug
        Native.display_struct_debug(self)
      end
    end

    class AppKitDisplayHandle < Data.define
      def debug
        Native.display_struct_debug(self)
      end
    end

    class UiKitDisplayHandle < Data.define
      def debug
        Native.display_struct_debug(self)
      end
    end

    class OrbitalDisplayHandle < Data.define
      def debug
        Native.display_struct_debug(self)
      end
    end

    class OhosDisplayHandle < Data.define
      def debug
        Native.display_struct_debug(self)
      end
    end

    class DrmDisplayHandle < Data.define(:fd)
      include CheckedDisplayStruct

      def debug
        Native.display_struct_debug(self)
      end
    end

    class GbmDisplayHandle < Data.define(:gbm_device)
      include CheckedDisplayStruct

      def debug
        Native.display_struct_debug(self)
      end
    end

    class WebDisplayHandle < Data.define
      def debug
        Native.display_struct_debug(self)
      end
    end

    class AndroidDisplayHandle < Data.define
      def debug
        Native.display_struct_debug(self)
      end
    end

    class HaikuDisplayHandle < Data.define
      def debug
        Native.display_struct_debug(self)
      end
    end
  end
end
