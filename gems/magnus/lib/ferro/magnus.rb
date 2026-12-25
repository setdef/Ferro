# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

# The extension and magnus's shared library run on the shared libraries of
# std, rb-sys, and bytes that ferro-std, ferro-rb_sys, and ferro-bytes put
# in the process.
require "ferro/std"
require "ferro/rb_sys"
require "ferro/bytes"
require_relative "magnus/version"

module Ferro
  module Magnus
    # Windows finds the DLL the extension imports, magnus's, only in a
    # folder added to its DLL search, so the extension's folder goes there
    # before Ruby loads the extension, by the means ferro-std uses for its
    # own (gems/magnus/docs/contributors/design.md, "Where the library is
    # found").
    dll_folders = Ferro::Std.const_get(:DllFolders)
    dll_folders.for_this_process.add(
      dll_folders.native_folder(
        File.join(File.dirname(File.expand_path(__FILE__)), "magnus"), "ferro_magnus",
        $LOAD_PATH.resolve_feature_path("ferro/magnus/ferro_magnus")
      )
    )
  end
end

require "ferro/magnus/ferro_magnus"

module Ferro
  module Magnus
    private_constant :Native
  end
end
