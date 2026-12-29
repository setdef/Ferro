# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

# The extension and once_cell's shared library run on the shared
# library of std that ferro-std puts in the process, and the extension on
# the ones of rb-sys, bytes, and magnus that ferro-rb_sys, ferro-bytes, and
# ferro-magnus put there.
require "ferro/std"
require "ferro/rb_sys"
require "ferro/bytes"
require "ferro/magnus"
require_relative "once_cell/version"

module Ferro
  module OnceCell
    # Windows finds the DLL the extension imports, once_cell's,
    # only in a folder added to its DLL search, so the extension's folder
    # goes there before Ruby loads the extension, by the means ferro-std
    # uses for its own (gems/once_cell/docs/contributors/design.md,
    # "Where the library is found").
    dll_folders = Ferro::Std.const_get(:DllFolders)
    dll_folders.for_this_process.add(
      dll_folders.native_folder(
        File.join(File.dirname(File.expand_path(__FILE__)), "once_cell"), "ferro_once_cell",
        $LOAD_PATH.resolve_feature_path("ferro/once_cell/ferro_once_cell")
      )
    )
  end
end

require "ferro/once_cell/ferro_once_cell"

module Ferro
  module OnceCell
    private_constant :Native
  end
end
