# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Unicode-3.0
#++

# The extension and icu_provider's shared library run on the shared library
# of std that ferro-std puts in the process, and the extension on the ones of
# rb-sys, bytes, and magnus that ferro-rb_sys, ferro-bytes, and ferro-magnus
# put there. icu_provider's library takes icu_locale_core,
# stable_deref_trait, writeable, yoke, zerofrom, zerotrie, and zerovec from
# the libraries their gems put there, and macOS records in it the libraries
# of the crates below it, those with no code too.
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
require_relative "icu_provider/version"

module Ferro
  module IcuProvider
    # Windows finds the DLL the extension imports, icu_provider's, only in
    # a folder added to its DLL search, so the extension's folder goes there
    # before Ruby loads the extension, by the means ferro-std uses for its own
    # (gems/icu_provider/docs/contributors/design.md, "Where the library is
    # found").
    dll_folders = Ferro::Std.const_get(:DllFolders)
    dll_folders.for_this_process.add(
      dll_folders.native_folder(
        File.join(File.dirname(File.expand_path(__FILE__)), "icu_provider"), "ferro_icu_provider",
        $LOAD_PATH.resolve_feature_path("ferro/icu_provider/ferro_icu_provider")
      )
    )
  end
end

require "ferro/icu_provider/ferro_icu_provider"

module Ferro
  module IcuProvider
    private_constant :Native
  end
end
