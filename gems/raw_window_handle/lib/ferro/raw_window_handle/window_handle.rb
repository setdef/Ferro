# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0 OR Zlib
#++

require "ferro/raw_window_handle/ferro_raw_window_handle"
require_relative "internal/holder"
require_relative "raw_window_handle"

module Ferro
  module RawWindowHandle
    class WindowHandle
      include Holder

      private_class_method :new

      def self.borrow_raw(raw)
        new(raw)
      end

      def initialize(raw) # :nodoc:
        raise TypeError, "wrong argument type #{raw.class} (expected #{RawWindowHandle})" unless raw.is_a?(RawWindowHandle)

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

      def window_handle
        self
      end

      def raw_window_handle
        warn("#{self.class}#raw_window_handle is deprecated: Use `HasWindowHandle` instead", uplevel: 1, category: :deprecated)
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
        Native.window_handle_debug(self)
      end

      def ==(other)
        other.is_a?(WindowHandle) && held == other.as_raw
      end

      def eql?(other)
        other.is_a?(WindowHandle) && held.eql?(other.as_raw)
      end

      def hash
        [WindowHandle, held].hash
      end
    end
  end
end
