# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0 OR MIT
#++

# The extension and global-hotkey's shared library run on the shared library
# of std that ferro-std puts in the process, and on the ones of rb-sys,
# bytes, and magnus that ferro-rb_sys, ferro-bytes, and ferro-magnus put
# there.
require "ferro/std"
require "ferro/rb_sys"
require "ferro/bytes"
require "ferro/magnus"
require_relative "global_hotkey/version"

module Ferro
  module GlobalHotkey
    # Windows finds the DLL the extension imports, global-hotkey's, only in a
    # folder added to its DLL search, so the extension's folder goes there
    # before Ruby loads the extension, by the means ferro-std uses for its
    # own (gems/global_hotkey/docs/contributors/design.md, "Where the library
    # is found").
    dll_folders = Ferro::Std.const_get(:DllFolders)
    dll_folders.for_this_process.add(
      dll_folders.native_folder(
        File.join(File.dirname(File.expand_path(__FILE__)), "global_hotkey"), "ferro_global_hotkey",
        $LOAD_PATH.resolve_feature_path("ferro/global_hotkey/ferro_global_hotkey")
      )
    )
  end
end

require "ferro/global_hotkey/ferro_global_hotkey"
require_relative "global_hotkey/internal/identity"
require_relative "global_hotkey/internal/ordering"
require_relative "global_hotkey/internal/data_members"
require_relative "global_hotkey/u32"
require_relative "global_hotkey/error"
require_relative "global_hotkey/hotkey"
require_relative "global_hotkey/hot_key_state"
require_relative "global_hotkey/global_hot_key_event"
require_relative "global_hotkey/global_hot_key_event_receiver"
require_relative "global_hotkey/global_hot_key_manager"

module Ferro
  #--
  # SPDX-SnippetBegin
  # SPDX-License-Identifier: Apache-2.0 OR MIT
  # SPDX-SnippetCopyrightText: 2022-2022 Tauri Programme within The Commons Conservancy
  # SPDX-SnippetComment: the crate overview from global-hotkey 0.11.0
  #   src/lib.rs:5-51
  #++

  module GlobalHotkey
    private_constant :PLATFORM, :Native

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

    def self.io_error(code, text, platform = PLATFORM) # :nodoc:
      # Ruby takes a nil message here; Steep's core signature does not.
      return SystemCallError.new(nil, code) if code && platform != :windows # steep:ignore ArgumentTypeMismatch

      IOError.new(text)
    end
    private_class_method :io_error

    def self.parts(hotkey) # :nodoc:
      raise TypeError, "wrong argument type #{hotkey.class} (expected #{Hotkey::HotKey})" unless hotkey.is_a?(Hotkey::HotKey)

      mods = hotkey.mods
      key = hotkey.key
      raise TypeError, "wrong argument type #{mods.class} (expected #{Hotkey::Modifiers})" unless mods.is_a?(Hotkey::Modifiers)
      raise TypeError, "wrong argument type #{key.class} (expected #{Hotkey::Code})" unless key.is_a?(Hotkey::Code)

      [mods.bits, key.to_s, hotkey.repeat, hotkey.id]
    end
    private_class_method :parts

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

module Ferro
  module GlobalHotkey
    DataMembers.resolve
    private_constant :DataMembers
  end
end
