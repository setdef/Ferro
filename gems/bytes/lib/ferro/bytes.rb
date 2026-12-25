# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

# The extension and bytes's shared library run on the shared library of
# std that ferro-std puts in the process, and the extension on the one of
# rb-sys that ferro-rb_sys puts there.
require "ferro/std"
require "ferro/rb_sys"
require_relative "bytes/version"

module Ferro
  module Bytes
    # Windows finds the DLL the extension imports, bytes's, only in a folder
    # added to its DLL search, so the extension's folder goes there before
    # Ruby loads the extension, by the means ferro-std uses for its own
    # (gems/bytes/docs/contributors/design.md, "Where the library is
    # found").
    dll_folders = Ferro::Std.const_get(:DllFolders)
    dll_folders.for_this_process.add(
      dll_folders.native_folder(
        File.join(File.dirname(File.expand_path(__FILE__)), "bytes"), "ferro_bytes",
        $LOAD_PATH.resolve_feature_path("ferro/bytes/ferro_bytes")
      )
    )
  end
end

require "ferro/bytes/ferro_bytes"

module Ferro
  module Bytes
    private_constant :Native
  end
end
