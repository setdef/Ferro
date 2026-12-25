# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Unicode-3.0
#++

# The extension and icu_locale_core's shared library run on the shared library
# of std that ferro-std puts in the process, and the extension on the ones of
# rb-sys, bytes, and magnus that ferro-rb_sys, ferro-bytes, and ferro-magnus
# put there. icu_locale_core's library takes litemap, tinystr, writeable, and
# zerovec from the libraries their gems put there, and macOS records the
# library of litemap in it.
require "ferro/std"
require "ferro/rb_sys"
require "ferro/bytes"
require "ferro/magnus"
require "ferro/zerovec"
require "ferro/tinystr"
require "ferro/litemap"
require "ferro/writeable"
require_relative "icu_locale_core/version"

module Ferro
  module IcuLocaleCore
    # Windows finds the DLL the extension imports, icu_locale_core's, only in
    # a folder added to its DLL search, so the extension's folder goes there
    # before Ruby loads the extension, by the means ferro-std uses for its own
    # (gems/icu_locale_core/docs/contributors/design.md, "Where the library is
    # found").
    dll_folders = Ferro::Std.const_get(:DllFolders)
    dll_folders.for_this_process.add(
      dll_folders.native_folder(
        File.join(File.dirname(File.expand_path(__FILE__)), "icu_locale_core"), "ferro_icu_locale_core",
        $LOAD_PATH.resolve_feature_path("ferro/icu_locale_core/ferro_icu_locale_core")
      )
    )
  end
end

require "ferro/icu_locale_core/ferro_icu_locale_core"

module Ferro
  module IcuLocaleCore
    private_constant :Native
  end
end
