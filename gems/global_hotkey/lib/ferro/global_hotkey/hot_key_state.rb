# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0 OR MIT
#++

module Ferro
  module GlobalHotkey
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: Apache-2.0 OR MIT
    # SPDX-SnippetCopyrightText: 2022-2022 Tauri Programme within The Commons Conservancy
    # SPDX-SnippetComment: HotKeyState and its docs from global-hotkey 0.11.0
    #   src/lib.rs:63-71
    #++

    class HotKeyState
      include Comparable

      private_class_method :new

      def initialize(name, index) # :nodoc:
        @name = name
        @index = index
        freeze
      end

      def debug
        Native.state_debug(@name)
      end

      def to_i
        @index
      end

      def <=>(other)
        @index <=> other.to_i if other.is_a?(HotKeyState)
      end

      def max(other)
        Ordering.greater?(self, other, HotKeyState) ? self : other
      end

      def min(other)
        Ordering.greater?(self, other, HotKeyState) ? other : self
      end

      def dup
        self
      end

      def clone(freeze: true)
        raise ArgumentError, "can't unfreeze #{self.class}" if freeze == false

        self
      end

      def _dump(_level)
        @name.to_s
      end

      def self._load(name)
        case name
        when "Pressed" then Pressed
        when "Released" then Released
        else raise ArgumentError, "no HotKeyState named #{name.inspect}"
        end
      end

      Pressed = new(:Pressed, 0)

      Released = new(:Released, 1)
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
