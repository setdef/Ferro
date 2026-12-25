# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Unicode-3.0
#++

# The extension and zerotrie's shared library run on the shared library of
# std that ferro-std puts in the process, and the extension on the ones of
# rb-sys, bytes, and magnus that ferro-rb_sys, ferro-bytes, and ferro-magnus
# put there. On macOS zerotrie's library records the libraries of litemap,
# yoke, zerofrom, zerovec, and stable_deref_trait, which their gems put
# there.
require "ferro/std"
require "ferro/rb_sys"
require "ferro/bytes"
require "ferro/magnus"
require "ferro/stable_deref_trait"
require "ferro/zerofrom"
require "ferro/litemap"
require "ferro/yoke"
require "ferro/zerovec"
require_relative "zerotrie/version"

module Ferro
  module Zerotrie
    # Windows finds the DLL the extension imports, zerotrie's, only in a folder
    # added to its DLL search, so the extension's folder goes there before
    # Ruby loads the extension, by the means ferro-std uses for its own
    # (gems/zerotrie/docs/contributors/design.md, "Where the library is found").
    dll_folders = Ferro::Std.const_get(:DllFolders)
    dll_folders.for_this_process.add(
      dll_folders.native_folder(
        File.join(File.dirname(File.expand_path(__FILE__)), "zerotrie"), "ferro_zerotrie",
        $LOAD_PATH.resolve_feature_path("ferro/zerotrie/ferro_zerotrie")
      )
    )
  end
end

require "ferro/zerotrie/ferro_zerotrie"

module Ferro
  module Zerotrie
    private_constant :Native
  end
end
