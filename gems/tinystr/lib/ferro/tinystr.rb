# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Unicode-3.0
#++

# The extension and tinystr's shared library run on the shared library of std
# that ferro-std puts in the process, and the extension on the ones of rb-sys,
# bytes, and magnus that ferro-rb_sys, ferro-bytes, and ferro-magnus put
# there. tinystr's library takes zerovec from ferro-zerovec's, which records
# the libraries of zerofrom and yoke, and yoke's records stable_deref_trait's,
# all of which their gems put there.
require "ferro/std"
require "ferro/rb_sys"
require "ferro/bytes"
require "ferro/magnus"
require "ferro/zerovec"
require_relative "tinystr/version"

module Ferro
  module Tinystr
    # Windows finds the DLL the extension imports, tinystr's, only in a folder
    # added to its DLL search, so the extension's folder goes there before
    # Ruby loads the extension, by the means ferro-std uses for its own
    # (gems/tinystr/docs/contributors/design.md, "Where the library is found").
    dll_folders = Ferro::Std.const_get(:DllFolders)
    dll_folders.for_this_process.add(
      dll_folders.native_folder(
        File.join(File.dirname(File.expand_path(__FILE__)), "tinystr"), "ferro_tinystr",
        $LOAD_PATH.resolve_feature_path("ferro/tinystr/ferro_tinystr")
      )
    )
  end
end

require "ferro/tinystr/ferro_tinystr"

module Ferro
  module Tinystr
    private_constant :Native
  end
end
