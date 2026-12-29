# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0
#++

# The extension and miette's shared library run on the shared library of
# std that ferro-std puts in the process, the extension on the ones of
# rb-sys, bytes, and magnus that ferro-rb_sys, ferro-bytes, and ferro-magnus
# put there, and the library on the ones ferro-cfg_if and ferro-unicode_width put there.
require "ferro/std"
require "ferro/rb_sys"
require "ferro/bytes"
require "ferro/magnus"
require "ferro/cfg_if"
require "ferro/unicode_width"
require_relative "miette/version"

module Ferro
  module Miette
    # Windows finds the DLL the extension imports, miette's,
    # only in a folder added to its DLL search, so the extension's folder
    # goes there before Ruby loads the extension, by the means ferro-std
    # uses for its own (gems/miette/docs/contributors/design.md,
    # "Where the library is found").
    dll_folders = Ferro::Std.const_get(:DllFolders)
    dll_folders.for_this_process.add(
      dll_folders.native_folder(
        File.join(File.dirname(File.expand_path(__FILE__)), "miette"), "ferro_miette",
        $LOAD_PATH.resolve_feature_path("ferro/miette/ferro_miette")
      )
    )
  end
end

require "ferro/miette/ferro_miette"

module Ferro
  module Miette
    private_constant :Native
  end
end
