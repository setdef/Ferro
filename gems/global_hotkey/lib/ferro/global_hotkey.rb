# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0 OR MIT
#++

# The extension and global-hotkey's shared library run on the shared library
# of std that ferro-std puts in the process, and on those of rb-sys, bytes,
# magnus, and each crate global-hotkey shares with another gem, which the gem
# of that crate puts there, each after the ones it is built on. The gem of a
# crate that only some systems use loads nothing on the others.
require "ferro/std"
require "ferro/rb_sys"
require "ferro/bytes"
require "ferro/magnus"
require "ferro/bitflags"
require "ferro/crossbeam_utils"
require "ferro/crossbeam_channel"
require "ferro/once_cell"
require "ferro/thiserror"
require "ferro/rustix"
require "ferro/x11rb"
require "ferro/objc2"
require "ferro/block2"
require "ferro/libc"
require "ferro/dispatch2"
require "ferro/objc2_core_foundation"
require "ferro/objc2_foundation"
require "ferro/objc2_core_graphics"
require "ferro/objc2_uniform_type_identifiers"
require "ferro/objc2_app_kit"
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

    def self.settle(result) # :nodoc:
      # A read of the channel answers its exception rather than raising it,
      # so that a test can read what a wait came to while Ruby is raising
      # another.
      case result
      in [:ok, value] then value
      in [:error, exception] then raise exception
      end
    end
    private_class_method :settle

    def self.io_error(code, text, platform = PLATFORM) # :nodoc:
      # Ruby takes a nil message here; Steep's core signature does not.
      return SystemCallError.new(nil, code) if code && platform != :windows # steep:ignore ArgumentTypeMismatch

      IOError.new(text)
    end
    private_class_method :io_error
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
