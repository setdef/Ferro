# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Unicode-3.0
#++

# The extension and icu_properties's shared library run on the shared library
# of std that ferro-std puts in the process, and the extension on the ones of
# rb-sys, bytes, and magnus that ferro-rb_sys, ferro-bytes, and ferro-magnus
# put there. icu_properties's library takes icu_collections,
# icu_locale_core, icu_properties_data, icu_provider, zerotrie, and zerovec
# from the libraries their gems put there, and macOS records in it the
# libraries of the crates below them, those with no code too.
require "ferro/std"
require "ferro/rb_sys"
require "ferro/bytes"
require "ferro/magnus"
require "ferro/stable_deref_trait"
require "ferro/zerofrom"
require "ferro/yoke"
require "ferro/zerovec"
require "ferro/writeable"
require "ferro/zerotrie"
require "ferro/icu_locale_core"
require "ferro/potential_utf"
require "ferro/utf8_iter"
require "ferro/icu_collections"
require "ferro/icu_provider"
require "ferro/icu_properties_data"
require_relative "icu_properties/version"

module Ferro
  module IcuProperties
    # Windows finds the DLL the extension imports, icu_properties's, only in
    # a folder added to its DLL search, so the extension's folder goes there
    # before Ruby loads the extension, by the means ferro-std uses for its own
    # (gems/icu_properties/docs/contributors/design.md, "Where the library is
    # found").
    dll_folders = Ferro::Std.const_get(:DllFolders)
    dll_folders.for_this_process.add(
      dll_folders.native_folder(
        File.join(File.dirname(File.expand_path(__FILE__)), "icu_properties"), "ferro_icu_properties",
        $LOAD_PATH.resolve_feature_path("ferro/icu_properties/ferro_icu_properties")
      )
    )
  end
end

require "ferro/icu_properties/ferro_icu_properties"

module Ferro
  module IcuProperties
    private_constant :Native
  end
end
