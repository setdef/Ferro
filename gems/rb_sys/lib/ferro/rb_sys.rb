# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

# The extension and rb-sys's shared library run on the shared library of
# std that ferro-std puts in the process.
require "ferro/std"
require_relative "rb_sys/version"

module Ferro
  module RbSys
    # Windows finds the DLL the extension imports, rb-sys's, only in a folder
    # added to its DLL search, so the extension's folder goes there before
    # Ruby loads the extension, by the means ferro-std uses for its own
    # (gems/rb_sys/docs/contributors/design.md, "Where the library is
    # found").
    dll_folders = Ferro::Std.const_get(:DllFolders)
    dll_folders.for_this_process.add(
      dll_folders.native_folder(
        File.join(File.dirname(File.expand_path(__FILE__)), "rb_sys"), "ferro_rb_sys",
        $LOAD_PATH.resolve_feature_path("ferro/rb_sys/ferro_rb_sys")
      )
    )
  end
end

require "ferro/rb_sys/ferro_rb_sys"

module Ferro
  module RbSys
    private_constant :Native
  end
end
