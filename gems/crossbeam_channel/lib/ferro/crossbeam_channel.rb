# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

# The extension and crossbeam-channel's shared library run on the shared
# library of std that ferro-std puts in the process, the extension on the ones
# of rb-sys, bytes, and magnus that ferro-rb_sys, ferro-bytes, and
# ferro-magnus put there, and the library on crossbeam-utils's, which
# ferro-crossbeam_utils puts there.
require "ferro/std"
require "ferro/rb_sys"
require "ferro/bytes"
require "ferro/magnus"
require "ferro/crossbeam_utils"
require_relative "crossbeam_channel/version"

module Ferro
  module CrossbeamChannel
    # Windows finds the DLL the extension imports, crossbeam-channel's,
    # only in a folder added to its DLL search, so the extension's folder
    # goes there before Ruby loads the extension, by the means ferro-std
    # uses for its own (gems/crossbeam_channel/docs/contributors/design.md,
    # "Where the library is found").
    dll_folders = Ferro::Std.const_get(:DllFolders)
    dll_folders.for_this_process.add(
      dll_folders.native_folder(
        File.join(File.dirname(File.expand_path(__FILE__)), "crossbeam_channel"), "ferro_crossbeam_channel",
        $LOAD_PATH.resolve_feature_path("ferro/crossbeam_channel/ferro_crossbeam_channel")
      )
    )
  end
end

require "ferro/crossbeam_channel/ferro_crossbeam_channel"

module Ferro
  module CrossbeamChannel
    private_constant :Native
  end
end
