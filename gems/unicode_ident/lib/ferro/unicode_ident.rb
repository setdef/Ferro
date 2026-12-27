# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: (MIT OR Apache-2.0) AND Unicode-3.0
#++

# The extension and unicode_ident's shared library run on the shared
# library of std that ferro-std puts in the process, and the extension on
# the ones of rb-sys, bytes, and magnus that ferro-rb_sys, ferro-bytes, and
# ferro-magnus put there.
require "ferro/std"
require "ferro/rb_sys"
require "ferro/bytes"
require "ferro/magnus"
require_relative "unicode_ident/version"

module Ferro
  module UnicodeIdent
    # Windows finds the DLL the extension imports, unicode_ident's,
    # only in a folder added to its DLL search, so the extension's folder
    # goes there before Ruby loads the extension, by the means ferro-std
    # uses for its own (gems/unicode_ident/docs/contributors/design.md,
    # "Where the library is found").
    dll_folders = Ferro::Std.const_get(:DllFolders)
    dll_folders.for_this_process.add(
      dll_folders.native_folder(
        File.join(File.dirname(File.expand_path(__FILE__)), "unicode_ident"), "ferro_unicode_ident",
        $LOAD_PATH.resolve_feature_path("ferro/unicode_ident/ferro_unicode_ident")
      )
    )
  end
end

require "ferro/unicode_ident/ferro_unicode_ident"

module Ferro
  module UnicodeIdent
    private_constant :Native
  end
end
