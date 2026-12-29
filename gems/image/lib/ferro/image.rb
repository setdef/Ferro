# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

# The extension and image's shared library run on the shared library of std
# that ferro-std puts in the process, the extension on the ones of rb-sys,
# bytes, and magnus that ferro-rb_sys, ferro-bytes, and ferro-magnus put
# there, and the library on those of the crates below image that have a
# gem, which each of those gems puts there.
require "ferro/std"
require "ferro/rb_sys"
require "ferro/bytes"
require "ferro/magnus"
require "ferro/bitflags"
require "ferro/cfg_if"
require "ferro/crossbeam_utils"
require "ferro/either"
require "ferro/libc"
require "ferro/log"
require "ferro/memchr"
require "ferro/num_traits"
require "ferro/smallvec"
require "ferro/stable_deref_trait"
require "ferro/thiserror"
require_relative "image/version"

module Ferro
  module Image
    # Windows finds the DLL the extension imports, image's,
    # only in a folder added to its DLL search, so the extension's folder
    # goes there before Ruby loads the extension, by the means ferro-std
    # uses for its own (gems/image/docs/contributors/design.md,
    # "Where the library is found").
    dll_folders = Ferro::Std.const_get(:DllFolders)
    dll_folders.for_this_process.add(
      dll_folders.native_folder(
        File.join(File.dirname(File.expand_path(__FILE__)), "image"), "ferro_image",
        $LOAD_PATH.resolve_feature_path("ferro/image/ferro_image")
      )
    )
  end
end

require "ferro/image/ferro_image"

module Ferro
  module Image
    private_constant :Native
  end
end
