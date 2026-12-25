# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Unicode-3.0
#++

# The extension and icu_collections's shared library run on the shared library
# of std that ferro-std puts in the process, and the extension on the ones of
# rb-sys, bytes, and magnus that ferro-rb_sys, ferro-bytes, and ferro-magnus
# put there. icu_collections's library uses the libraries of potential_utf,
# utf8_iter, yoke, zerofrom, and zerovec, and those use the libraries of
# writeable and stable_deref_trait, which their gems put there.
require "ferro/std"
require "ferro/rb_sys"
require "ferro/bytes"
require "ferro/magnus"
require "ferro/stable_deref_trait"
require "ferro/zerofrom"
require "ferro/yoke"
require "ferro/zerovec"
require "ferro/writeable"
require "ferro/potential_utf"
require "ferro/utf8_iter"
require_relative "icu_collections/version"

module Ferro
  module IcuCollections
    # Windows finds the DLL the extension imports, icu_collections's, only in
    # a folder added to its DLL search, so the extension's folder goes there
    # before Ruby loads the extension, by the means ferro-std uses for its own
    # (gems/icu_collections/docs/contributors/design.md, "Where the library is
    # found").
    dll_folders = Ferro::Std.const_get(:DllFolders)
    dll_folders.for_this_process.add(
      dll_folders.native_folder(
        File.join(File.dirname(File.expand_path(__FILE__)), "icu_collections"), "ferro_icu_collections",
        $LOAD_PATH.resolve_feature_path("ferro/icu_collections/ferro_icu_collections")
      )
    )
  end
end

require "ferro/icu_collections/ferro_icu_collections"

module Ferro
  module IcuCollections
    private_constant :Native
  end
end
