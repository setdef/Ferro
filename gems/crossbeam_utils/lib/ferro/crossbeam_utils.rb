# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

# The extension and crossbeam-utils's shared library run on the shared
# library of std that ferro-std puts in the process, and the extension on
# the ones of rb-sys, bytes, and magnus that ferro-rb_sys, ferro-bytes, and
# ferro-magnus put there.
require "ferro/std"
require "ferro/rb_sys"
require "ferro/bytes"
require "ferro/magnus"
require_relative "crossbeam_utils/version"

module Ferro
  module CrossbeamUtils
    # Windows finds the DLL the extension imports, crossbeam-utils's,
    # only in a folder added to its DLL search, so the extension's folder
    # goes there before Ruby loads the extension, by the means ferro-std
    # uses for its own (gems/crossbeam_utils/docs/contributors/design.md,
    # "Where the library is found").
    dll_folders = Ferro::Std.const_get(:DllFolders)
    dll_folders.for_this_process.add(
      dll_folders.native_folder(
        File.join(File.dirname(File.expand_path(__FILE__)), "crossbeam_utils"), "ferro_crossbeam_utils",
        $LOAD_PATH.resolve_feature_path("ferro/crossbeam_utils/ferro_crossbeam_utils")
      )
    )
  end
end

require "ferro/crossbeam_utils/ferro_crossbeam_utils"

module Ferro
  module CrossbeamUtils
    private_constant :Native
  end
end
