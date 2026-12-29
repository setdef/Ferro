# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

# The extension and num-traits's shared library run on the shared
# library of std that ferro-std puts in the process, and the extension on
# the ones of rb-sys, bytes, and magnus that ferro-rb_sys, ferro-bytes, and
# ferro-magnus put there.
require "ferro/std"
require "ferro/rb_sys"
require "ferro/bytes"
require "ferro/magnus"
require_relative "num_traits/version"

module Ferro
  module NumTraits
    # Windows finds the DLL the extension imports, num-traits's,
    # only in a folder added to its DLL search, so the extension's folder
    # goes there before Ruby loads the extension, by the means ferro-std
    # uses for its own (gems/num_traits/docs/contributors/design.md,
    # "Where the library is found").
    dll_folders = Ferro::Std.const_get(:DllFolders)
    dll_folders.for_this_process.add(
      dll_folders.native_folder(
        File.join(File.dirname(File.expand_path(__FILE__)), "num_traits"), "ferro_num_traits",
        $LOAD_PATH.resolve_feature_path("ferro/num_traits/ferro_num_traits")
      )
    )
  end
end

require "ferro/num_traits/ferro_num_traits"

module Ferro
  module NumTraits
    private_constant :Native
  end
end
