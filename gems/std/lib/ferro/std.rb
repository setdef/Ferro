# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "rbconfig"
require_relative "std/version"
require_relative "std/internal/dll_folders"
require_relative "std/internal/library_features"

module Ferro
  module Std
    private_constant :DllFolders

    # Windows finds the DLL the extension imports, std's, only in a folder
    # added to its DLL search, so the extension's folder goes there before
    # Ruby loads the extension (gems/std/docs/contributors/design.md,
    # "Where the library is found").
    DllFolders.for_this_process.add(
      DllFolders.native_folder(
        File.join(File.dirname(File.expand_path(__FILE__)), "std"), "ferro_std", $LOAD_PATH.resolve_feature_path("ferro/std/ferro_std")
      )
    )
  end
end

require "ferro/std/ferro_std"

module Ferro
  module Std
    private_constant :Native
  end
end
