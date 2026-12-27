# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

# The extension and regex's shared library run on the shared library of std
# that ferro-std puts in the process, the extension on the ones of rb-sys,
# bytes, and magnus that ferro-rb_sys, ferro-bytes, and ferro-magnus put
# there, and regex's library on the one of memchr that ferro-memchr puts
# there.
require "ferro/std"
require "ferro/rb_sys"
require "ferro/bytes"
require "ferro/magnus"
require "ferro/memchr"
require_relative "regex/version"

module Ferro
  module Regex
    # Windows finds the DLL the extension imports, regex's, only in a folder
    # added to its DLL search, so the extension's folder goes there before
    # Ruby loads the extension, by the means ferro-std uses for its own
    # (gems/regex/docs/contributors/design.md, "Where the library is found").
    dll_folders = Ferro::Std.const_get(:DllFolders)
    dll_folders.for_this_process.add(
      dll_folders.native_folder(
        File.join(File.dirname(File.expand_path(__FILE__)), "regex"), "ferro_regex",
        $LOAD_PATH.resolve_feature_path("ferro/regex/ferro_regex")
      )
    )
  end
end

require "ferro/regex/ferro_regex"

module Ferro
  module Regex
    private_constant :Native
  end
end
