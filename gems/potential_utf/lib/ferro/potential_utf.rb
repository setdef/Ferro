# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Unicode-3.0
#++

# The extension and potential_utf's shared library run on the shared library
# of std that ferro-std puts in the process, and the extension on the ones of
# rb-sys, bytes, and magnus that ferro-rb_sys, ferro-bytes, and ferro-magnus
# put there. potential_utf's library records the libraries of zerovec and
# writeable, zerovec's records those of zerofrom and yoke, and yoke's records
# stable_deref_trait's, which their gems put there.
require "ferro/std"
require "ferro/rb_sys"
require "ferro/bytes"
require "ferro/magnus"
require "ferro/stable_deref_trait"
require "ferro/zerofrom"
require "ferro/yoke"
require "ferro/zerovec"
require "ferro/writeable"
require_relative "potential_utf/version"

module Ferro
  module PotentialUtf
    # Windows finds the DLL the extension imports, potential_utf's, only in a folder
    # added to its DLL search, so the extension's folder goes there before
    # Ruby loads the extension, by the means ferro-std uses for its own
    # (gems/potential_utf/docs/contributors/design.md, "Where the library is found").
    dll_folders = Ferro::Std.const_get(:DllFolders)
    dll_folders.for_this_process.add(
      dll_folders.native_folder(
        File.join(File.dirname(File.expand_path(__FILE__)), "potential_utf"), "ferro_potential_utf",
        $LOAD_PATH.resolve_feature_path("ferro/potential_utf/ferro_potential_utf")
      )
    )
  end
end

require "ferro/potential_utf/ferro_potential_utf"

module Ferro
  module PotentialUtf
    private_constant :Native
  end
end
