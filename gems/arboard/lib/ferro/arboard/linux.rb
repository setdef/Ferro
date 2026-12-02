# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "ferro/arboard/ferro_arboard"
require_relative "get"
require_relative "set"
require_relative "clear"

# arboard compiles these only for X11 and Wayland systems (src/lib.rs:24-28),
# and the native extension reports which platform it was built for.
return unless Ferro::Arboard.const_get(:PLATFORM) == :linux

module Ferro
  module Arboard
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: Apache-2.0 OR MIT
    # SPDX-SnippetCopyrightText: 2022 The Arboard contributors
    # SPDX-SnippetComment: LinuxClipboardKind, GetExtLinux, SetExtLinux, and
    #   ClearExtLinux and their docs from arboard 3.7.0
    #   src/platform/linux/mod.rs:95-122, 197-211, 307-408, 432-459
    #++

    class LinuxClipboardKind
      private_class_method :new

      class << self
        # The three constants are the only kinds.
        undef_method :allocate
      end

      def initialize(name) # :nodoc:
        @name = name
        freeze
      end

      def dup
        self
      end

      def clone(freeze: true)
        raise ArgumentError, "can't unfreeze #{self.class}" if freeze == false

        self
      end

      def debug
        Native.linux_clipboard_kind_debug(@name)
      end

      def to_i
        Native.linux_clipboard_kind_to_i(@name)
      end

      private def _dump(_level)
        @name.to_s
      end

      def self._load(name)
        case name
        when "Clipboard" then Clipboard
        when "Primary" then Primary
        when "Secondary" then Secondary
        else raise ArgumentError, "no LinuxClipboardKind named #{name.inspect}"
        end
      end
      private_class_method :_load

      Clipboard = new(:Clipboard)

      Primary = new(:Primary)

      Secondary = new(:Secondary)

      def self.variant(selection) # :nodoc:
        case selection
        when LinuxClipboardKind then selection.instance_variable_get(:@name)
        else raise TypeError, "wrong argument type #{selection.class} (expected #{self})"
        end
      end
      private_class_method :variant
    end

    module GetExtLinux
      def clipboard(selection)
        live!
        @selection = LinuxClipboardKind.__send__(:variant, selection)
        self
      end
    end

    module SetExtLinux
      def wait
        live!
        @wait = :forever
        self
      end

      def wait_until(deadline)
        live!
        raise TypeError, "wrong argument type #{deadline.class} (expected Numeric)" unless deadline.is_a?(Numeric)

        seconds = _ = Float(deadline)
        Native.linux_check_deadline(seconds - Process.clock_gettime(Process::CLOCK_MONOTONIC))
        @wait = seconds
        self
      end

      def wait_once
        live!
        @wait = :once
        self
      end

      def clipboard(selection)
        live!
        @selection = LinuxClipboardKind.__send__(:variant, selection)
        self
      end

      def exclude_from_history
        live!
        @exclude_from_history = true
        self
      end
    end

    module ClearExtLinux
      def clipboard(selection)
        consume("ClearExtLinux#clipboard")
        @clipboard.__send__(:native_clear, LinuxClipboardKind.__send__(:variant, selection))
      end
    end

    class Get
      include GetExtLinux
    end

    class Set
      include SetExtLinux
    end

    class Clear
      include ClearExtLinux
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
