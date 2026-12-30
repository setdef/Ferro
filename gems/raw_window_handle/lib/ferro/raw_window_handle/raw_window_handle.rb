# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0 OR Zlib
#++

require "ferro/raw_window_handle/ferro_raw_window_handle"
require_relative "handles"
require_relative "internal/holder"

module Ferro
  module RawWindowHandle
    class RawWindowHandle
      include Holder

      private_class_method :new

      def self.from(handle)
        if handle.is_a?(WindowHandle)
          raw = handle.as_raw
          return raw if raw.is_a?(self)

          handle = raw.deconstruct.first
        end
        own, = VARIANTS.find { |_, variant| self <= variant }
        if own
          raise TypeError, "wrong argument type #{handle.class} (expected #{own})" unless handle.is_a?(own)

          return new(handle)
        end
        _, variant = VARIANTS.find { |struct, _| handle.is_a?(struct) }
        raise TypeError, "wrong argument type #{handle.class} (expected one of the handle classes of #{self}'s variants)" unless variant

        variant.new(handle)
      end

      def initialize(handle) # :nodoc:
        struct, = VARIANTS.find { |_, variant| is_a?(variant) }
        raise TypeError, "wrong argument type #{handle.class} (expected #{struct})" unless struct && handle.is_a?(struct)

        hold(handle)
      end

      def deconstruct
        [held]
      end

      def to_a
        deconstruct
      end

      def dup
        self
      end

      def clone(freeze: true)
        raise ArgumentError, "can't unfreeze #{self.class}" if freeze == false

        self
      end

      def debug
        Native.raw_window_handle_debug(self)
      end

      def ==(other)
        other.is_a?(RawWindowHandle) && deconstruct == other.deconstruct
      end

      def eql?(other)
        other.is_a?(RawWindowHandle) && deconstruct.eql?(other.deconstruct)
      end

      def hash
        [RawWindowHandle, held].hash
      end

      class UiKit < RawWindowHandle
        public_class_method :new
      end

      class AppKit < RawWindowHandle
        public_class_method :new
      end

      class Orbital < RawWindowHandle
        public_class_method :new
      end

      class OhosNdk < RawWindowHandle
        public_class_method :new
      end

      class Xlib < RawWindowHandle
        public_class_method :new
      end

      class Xcb < RawWindowHandle
        public_class_method :new
      end

      class Wayland < RawWindowHandle
        public_class_method :new
      end

      class Drm < RawWindowHandle
        public_class_method :new
      end

      class Gbm < RawWindowHandle
        public_class_method :new
      end

      class Win32 < RawWindowHandle
        public_class_method :new
      end

      class WinRt < RawWindowHandle
        public_class_method :new
      end

      class Web < RawWindowHandle
        public_class_method :new
      end

      class WebCanvas < RawWindowHandle
        public_class_method :new
      end

      class WebOffscreenCanvas < RawWindowHandle
        public_class_method :new
      end

      class AndroidNdk < RawWindowHandle
        public_class_method :new
      end

      class Haiku < RawWindowHandle
        public_class_method :new
      end

      VARIANTS = {
        UiKitWindowHandle => UiKit,
        AppKitWindowHandle => AppKit,
        OrbitalWindowHandle => Orbital,
        OhosNdkWindowHandle => OhosNdk,
        XlibWindowHandle => Xlib,
        XcbWindowHandle => Xcb,
        WaylandWindowHandle => Wayland,
        DrmWindowHandle => Drm,
        GbmWindowHandle => Gbm,
        Win32WindowHandle => Win32,
        WinRtWindowHandle => WinRt,
        WebWindowHandle => Web,
        WebCanvasWindowHandle => WebCanvas,
        WebOffscreenCanvasWindowHandle => WebOffscreenCanvas,
        AndroidNdkWindowHandle => AndroidNdk,
        HaikuWindowHandle => Haiku,
      }.freeze
      private_constant :VARIANTS
    end
  end
end
