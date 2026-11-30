# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: Apache-2.0 OR MIT
#++

require_relative "global_hotkey/version"
require "ferro/global_hotkey/ferro_global_hotkey"
require_relative "global_hotkey/error"
require_relative "global_hotkey/hotkey"
require_relative "global_hotkey/hot_key_state"
require_relative "global_hotkey/global_hot_key_event"
require_relative "global_hotkey/global_hot_key_event_receiver"
require_relative "global_hotkey/global_hot_key_manager"

# Gems that bind Rust crates to Ruby one to one.
#
# Rust has well-tested crates for jobs Ruby's standard library leaves
# alone, such as global hotkeys. Each Ferro gem binds one crate, keeps its
# names and behavior, and adds nothing of its own.
module Ferro
  #--
  # SPDX-SnippetBegin
  # SPDX-License-Identifier: Apache-2.0 OR MIT
  # SPDX-SnippetCopyrightText: 2022-2022 Tauri Programme within The Commons Conservancy
  # SPDX-SnippetComment: the crate overview from global-hotkey 0.10.0
  #   src/lib.rs:5-51
  #++

  # Global hotkeys for desktop applications, through global-hotkey 0.10.0.
  #
  # A keyboard shortcut normally reaches only the window that has focus.
  # A launcher, a push-to-talk button, or a screenshot tool wants its
  # shortcut to work from anywhere, and each system offers that its own
  # way: Carbon hot keys on macOS, +RegisterHotKey+ on Windows, X11 key
  # grabs on Linux.
  #
  # This module binds global-hotkey (https://github.com/tauri-apps/global-hotkey)
  # one to one. Build a Hotkey::HotKey, register it with a
  # GlobalHotKeyManager, and read each press and release as a
  # GlobalHotKeyEvent from GlobalHotKeyEvent.receiver, or hand
  # GlobalHotKeyEvent.set_event_handler a block. It works on Windows,
  # macOS, and Linux (X11 only).
  #
  # Events need an event loop, as global-hotkey's own notes say. On
  # Windows a win32 event loop must be running on the thread. It doesn't
  # need to be the main thread, but you have to create the manager on the
  # same thread as the event loop. On macOS an event loop must be running
  # on the main thread, so you also need to create the manager on the main
  # thread. A windowed app's loop does this, such as the tao loop Tokra
  # runs. Without one, registering works and no event ever arrives. On
  # Linux global-hotkey runs a thread of its own, so events arrive with no
  # loop, but only from an X server.
  #
  # === Examples
  #
  #   require "ferro/global_hotkey"
  #
  #   hotkey = Ferro::GlobalHotkey::Hotkey
  #   manager = Ferro::GlobalHotkey::GlobalHotKeyManager.new
  #   shift_d = hotkey::HotKey.new(hotkey::Modifiers::SHIFT, hotkey::Code::KeyD)
  #   manager.register(shift_d)
  #
  #   # Inside your app's event loop:
  #   event = Ferro::GlobalHotkey::GlobalHotKeyEvent.receiver.recv
  #   puts "#{event.state.debug} #{event.id}" if event.id == shift_d.id
  module GlobalHotkey
    private_constant :PLATFORM, :Native

    # The value in +result+, a native <tt>[:ok, value]</tt>, or the
    # exception a native <tt>[:error, path, message, field]</tt> names,
    # raised. +path+ is a class path under this module, and +field+ the
    # value its variant carries: +nil+, <tt>[:text, string]</tt>,
    # <tt>[:hotkey, parts]</tt>, <tt>[:os, code, text]</tt> for an
    # +OsError+'s +io::Error+, or <tt>[:parse, path, text]</tt> for an
    # Error::HotKeyParseError's parse error.
    def self.settle(result, platform = PLATFORM) # :nodoc:
      case result
      in [:ok, value]
        value
      in [:error, String => path, String => message, field]
        error_class = path.split("::").reduce(self) { |namespace, name| namespace.const_get(name, false) }
        # A variant with a field builds the crate's message from it, as
        # Rust does, so only a fieldless failure takes +message+.
        case field
        in nil then raise error_class, message
        in [:text, String => text] then raise error_class.new(text)
        in [:hotkey, parts] then raise error_class.new(Hotkey::HotKey.__send__(:from_parts, parts))
        in [:parse, String => parse_path, String => text]
          parse_class = parse_path.split("::").reduce(self) { |namespace, name| namespace.const_get(name, false) }
          raise error_class.new(parse_class.new(text))
        in [:os, code, String => text]
          error = error_class.new(io_error(code, text, platform))
          error.__send__(:raw_os_error=, code)
          raise error
        end
      end
    end
    private_class_method :settle

    # The Ruby value of an +io::Error+: on Unix, the +Errno+ class of its
    # OS error code (a plain +SystemCallError+ for a code Ruby has no
    # +Errno+ class for); otherwise, and for an error without a code,
    # +IOError+ with Rust's text, as
    # ferro-rfd and ferro-url do (doc/contributors/design/gems/rfd.md,
    # "The errors the gem raises itself"; doc/contributors/design/gems/url.md,
    # "socket_addrs and the GVL").
    def self.io_error(code, text, platform = PLATFORM) # :nodoc:
      # Ruby takes a nil message here; Steep's core signature does not.
      return SystemCallError.new(nil, code) if code && platform != :windows # steep:ignore ArgumentTypeMismatch

      IOError.new(text)
    end
    private_class_method :io_error

    # The parts of +hotkey+ the native layer rebuilds the Rust value from:
    # its modifiers' bits, its key's name, and its id. Anything but a
    # Hotkey::HotKey raises +TypeError+ as Ruby words a wrong argument
    # type.
    def self.parts(hotkey) # :nodoc:
      raise TypeError, "wrong argument type #{hotkey.class} (expected #{Hotkey::HotKey})" unless hotkey.is_a?(Hotkey::HotKey)

      mods = hotkey.mods
      key = hotkey.key
      raise TypeError, "wrong argument type #{mods.class} (expected #{Hotkey::Modifiers})" unless mods.is_a?(Hotkey::Modifiers)
      raise TypeError, "wrong argument type #{key.class} (expected #{Hotkey::Code})" unless key.is_a?(Hotkey::Code)

      [mods.bits, key.to_s, hotkey.id]
    end
    private_class_method :parts

    # The event a native <tt>[id, state]</tt> pair describes.
    def self.event(pair) # :nodoc:
      id, state = pair
      GlobalHotKeyEvent.new(id:, state: HotKeyState.const_get(state, false))
    end
    private_class_method :event
  end

  #--
  # SPDX-SnippetEnd
  #++
end
