# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0
#++

# The extension and dpi's shared library run on the shared library of std
# that ferro-std puts in the process, and on the ones of rb-sys, bytes, and
# magnus that ferro-rb_sys, ferro-bytes, and ferro-magnus put there.
require "ferro/std"
require "ferro/rb_sys"
require "ferro/bytes"
require "ferro/magnus"
require_relative "dpi/version"

module Ferro
  module Dpi
    # Windows finds the DLL the extension imports, dpi's, only in a folder
    # added to its DLL search, so the extension's folder goes there before
    # Ruby loads the extension, by the means ferro-std uses for its own
    # (gems/dpi/docs/contributors/design.md, "Where the library is found").
    dll_folders = Ferro::Std.const_get(:DllFolders)
    dll_folders.for_this_process.add(
      dll_folders.native_folder(
        File.join(File.dirname(File.expand_path(__FILE__)), "dpi"), "ferro_dpi",
        $LOAD_PATH.resolve_feature_path("ferro/dpi/ferro_dpi")
      )
    )
  end
end

require "ferro/dpi/ferro_dpi"
require_relative "dpi/internal/record"
require_relative "dpi/types"
require_relative "dpi/internal/data_members"

module Ferro
  module Dpi
    private_constant :PLATFORM, :Native

    DataMembers.resolve
    private_constant :DataMembers
  end
end
