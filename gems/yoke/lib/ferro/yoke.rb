# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Unicode-3.0
#++

# The extension and yoke's shared library run on the shared library of std
# that ferro-std puts in the process, and the extension on the ones of
# rb-sys, bytes, and magnus that ferro-rb_sys, ferro-bytes, and ferro-magnus
# put there. On macOS yoke's library records the libraries of
# stable_deref_trait and zerofrom, which their gems put there.
require "ferro/std"
require "ferro/rb_sys"
require "ferro/bytes"
require "ferro/magnus"
require "ferro/stable_deref_trait"
require "ferro/zerofrom"
require_relative "yoke/version"

module Ferro
  module Yoke
    # Windows finds the DLL the extension imports, yoke's, only in a folder
    # added to its DLL search, so the extension's folder goes there before
    # Ruby loads the extension, by the means ferro-std uses for its own
    # (gems/yoke/docs/contributors/design.md, "Where the library is found").
    dll_folders = Ferro::Std.const_get(:DllFolders)
    dll_folders.for_this_process.add(
      dll_folders.native_folder(
        File.join(File.dirname(File.expand_path(__FILE__)), "yoke"), "ferro_yoke",
        $LOAD_PATH.resolve_feature_path("ferro/yoke/ferro_yoke")
      )
    )
  end
end

require "ferro/yoke/ferro_yoke"

module Ferro
  module Yoke
    private_constant :Native
  end
end
