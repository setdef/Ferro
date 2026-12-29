# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

# The extension and unicode-width's shared library run on the shared
# library of std that ferro-std puts in the process, and the extension on
# the ones of rb-sys, bytes, and magnus that ferro-rb_sys, ferro-bytes, and
# ferro-magnus put there.
require "ferro/std"
require "ferro/rb_sys"
require "ferro/bytes"
require "ferro/magnus"
require_relative "unicode_width/version"

module Ferro
  module UnicodeWidth
    # Windows finds the DLL the extension imports, unicode-width's,
    # only in a folder added to its DLL search, so the extension's folder
    # goes there before Ruby loads the extension, by the means ferro-std
    # uses for its own (gems/unicode_width/docs/contributors/design.md,
    # "Where the library is found").
    dll_folders = Ferro::Std.const_get(:DllFolders)
    dll_folders.for_this_process.add(
      dll_folders.native_folder(
        File.join(File.dirname(File.expand_path(__FILE__)), "unicode_width"), "ferro_unicode_width",
        $LOAD_PATH.resolve_feature_path("ferro/unicode_width/ferro_unicode_width")
      )
    )
  end
end

require "ferro/unicode_width/ferro_unicode_width"

module Ferro
  module UnicodeWidth
    private_constant :Native
  end
end
