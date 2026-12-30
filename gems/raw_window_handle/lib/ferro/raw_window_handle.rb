# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0 OR Zlib
#++

# The extension and raw-window-handle's shared library run on the shared
# library of std that ferro-std puts in the process, and on the ones of
# rb-sys, bytes, and magnus that ferro-rb_sys, ferro-bytes, and ferro-magnus
# put there. On macOS the library also runs on those of objc2, block2, libc,
# bitflags, and dispatch2, whose gems load nothing where no Ferro gem uses
# their crates (docs/contributors/design/repository.md, "A crate that only some
# systems use").
require "ferro/std"
require "ferro/rb_sys"
require "ferro/bytes"
require "ferro/magnus"
require "ferro/objc2"
require "ferro/block2"
require "ferro/libc"
require "ferro/bitflags"
require "ferro/dispatch2"
require_relative "raw_window_handle/version"

module Ferro
  module RawWindowHandle
    # Windows finds the DLL the extension imports, raw-window-handle's, only in a
    # folder added to its DLL search, so the extension's folder goes there
    # before Ruby loads the extension, by the means ferro-std uses for its
    # own (gems/raw_window_handle/docs/contributors/design.md, "Where the library
    # is found").
    dll_folders = Ferro::Std.const_get(:DllFolders)
    dll_folders.for_this_process.add(
      dll_folders.native_folder(
        File.join(File.dirname(File.expand_path(__FILE__)), "raw_window_handle"), "ferro_raw_window_handle",
        $LOAD_PATH.resolve_feature_path("ferro/raw_window_handle/ferro_raw_window_handle")
      )
    )
  end
end

require "ferro/raw_window_handle/ferro_raw_window_handle"
require_relative "raw_window_handle/internal/data_members"
require_relative "raw_window_handle/handle_error"
require_relative "raw_window_handle/handles"
require_relative "raw_window_handle/raw_window_handle"
require_relative "raw_window_handle/raw_display_handle"
require_relative "raw_window_handle/window_handle"
require_relative "raw_window_handle/display_handle"
require_relative "raw_window_handle/has_raw_window_handle"
require_relative "raw_window_handle/has_raw_display_handle"

module Ferro
  module RawWindowHandle
    private_constant :PLATFORM, :Native

    DataMembers.resolve
    private_constant :DataMembers
  end
end
