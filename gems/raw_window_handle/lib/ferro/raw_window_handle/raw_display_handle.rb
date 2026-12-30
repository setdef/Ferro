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
    class RawDisplayHandle
      include Holder

      private_class_method :new

      def self.from(handle)
        if handle.is_a?(DisplayHandle)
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
        Native.raw_display_handle_debug(self)
      end

      def ==(other)
        other.is_a?(RawDisplayHandle) && deconstruct == other.deconstruct
      end

      def eql?(other)
        other.is_a?(RawDisplayHandle) && deconstruct.eql?(other.deconstruct)
      end

      def hash
        [RawDisplayHandle, held].hash
      end

      class UiKit < RawDisplayHandle
        public_class_method :new
      end

      class AppKit < RawDisplayHandle
        public_class_method :new
      end

      class Orbital < RawDisplayHandle
        public_class_method :new
      end

      class Ohos < RawDisplayHandle
        public_class_method :new
      end

      class Xlib < RawDisplayHandle
        public_class_method :new
      end

      class Xcb < RawDisplayHandle
        public_class_method :new
      end

      class Wayland < RawDisplayHandle
        public_class_method :new
      end

      class Drm < RawDisplayHandle
        public_class_method :new
      end

      class Gbm < RawDisplayHandle
        public_class_method :new
      end

      class Windows < RawDisplayHandle
        public_class_method :new
      end

      class Web < RawDisplayHandle
        public_class_method :new
      end

      class Android < RawDisplayHandle
        public_class_method :new
      end

      class Haiku < RawDisplayHandle
        public_class_method :new
      end

      VARIANTS = {
        UiKitDisplayHandle => UiKit,
        AppKitDisplayHandle => AppKit,
        OrbitalDisplayHandle => Orbital,
        OhosDisplayHandle => Ohos,
        XlibDisplayHandle => Xlib,
        XcbDisplayHandle => Xcb,
        WaylandDisplayHandle => Wayland,
        DrmDisplayHandle => Drm,
        GbmDisplayHandle => Gbm,
        WindowsDisplayHandle => Windows,
        WebDisplayHandle => Web,
        AndroidDisplayHandle => Android,
        HaikuDisplayHandle => Haiku,
      }.freeze
      private_constant :VARIANTS
    end
  end
end
