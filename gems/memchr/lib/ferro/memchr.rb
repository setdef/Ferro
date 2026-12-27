# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Unlicense
#++

# The extension and memchr's shared library run on the shared
# library of std that ferro-std puts in the process, and the extension on
# the ones of rb-sys, bytes, and magnus that ferro-rb_sys, ferro-bytes, and
# ferro-magnus put there.
require "ferro/std"
require "ferro/rb_sys"
require "ferro/bytes"
require "ferro/magnus"
require_relative "memchr/version"

module Ferro
  module Memchr
    # Windows finds the DLL the extension imports, memchr's,
    # only in a folder added to its DLL search, so the extension's folder
    # goes there before Ruby loads the extension, by the means ferro-std
    # uses for its own (gems/memchr/docs/contributors/design.md,
    # "Where the library is found").
    dll_folders = Ferro::Std.const_get(:DllFolders)
    dll_folders.for_this_process.add(
      dll_folders.native_folder(
        File.join(File.dirname(File.expand_path(__FILE__)), "memchr"), "ferro_memchr",
        $LOAD_PATH.resolve_feature_path("ferro/memchr/ferro_memchr")
      )
    )
  end
end

require "ferro/memchr/ferro_memchr"

module Ferro
  module Memchr
    private_constant :Native
  end
end
