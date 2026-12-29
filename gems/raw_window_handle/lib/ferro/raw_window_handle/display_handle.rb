# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0 OR Zlib
#++

require "ferro/raw_window_handle/ferro_raw_window_handle"
require_relative "internal/holder"
require_relative "raw_display_handle"

module Ferro
  module RawWindowHandle
    class DisplayHandle
      include Holder

      private_class_method :new

      def self.borrow_raw(raw)
        new(raw)
      end

      def self.uikit
        borrow_raw(RawDisplayHandle.from(UiKitDisplayHandle.new))
      end

      def self.appkit
        borrow_raw(RawDisplayHandle.from(AppKitDisplayHandle.new))
      end

      def self.orbital
        borrow_raw(RawDisplayHandle.from(OrbitalDisplayHandle.new))
      end

      def self.ohos
        borrow_raw(RawDisplayHandle.from(OhosDisplayHandle.new))
      end

      def self.windows
        borrow_raw(RawDisplayHandle.from(WindowsDisplayHandle.new))
      end

      def self.web
        borrow_raw(RawDisplayHandle.from(WebDisplayHandle.new))
      end

      def self.android
        borrow_raw(RawDisplayHandle.from(AndroidDisplayHandle.new))
      end

      def self.haiku
        borrow_raw(RawDisplayHandle.from(HaikuDisplayHandle.new))
      end

      def initialize(raw) # :nodoc:
        raise TypeError, "wrong argument type #{raw.class} (expected #{RawDisplayHandle})" unless raw.is_a?(RawDisplayHandle)

        hold(raw)
      end

      def as_raw
        held
      end

      def as_ref
        held
      end

      def borrow
        held
      end

      def display_handle
        self
      end

      def raw_display_handle
        warn("#{self.class}#raw_display_handle is deprecated: Use `HasDisplayHandle` instead", uplevel: 1, category: :deprecated)
        held
      end

      def dup
        self
      end

      def clone(freeze: true)
        raise ArgumentError, "can't unfreeze #{self.class}" if freeze == false

        self
      end

      def debug
        Native.display_handle_debug(self)
      end

      def ==(other)
        other.is_a?(DisplayHandle) && held == other.as_raw
      end

      def eql?(other)
        other.is_a?(DisplayHandle) && held.eql?(other.as_raw)
      end

      def hash
        [DisplayHandle, held].hash
      end
    end
  end
end
