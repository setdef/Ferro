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

    # Windows doesn't look for std's DLL, which the extension imports, in the
    # extension's folder, so the DLL is loaded from there by its full path
    # before Ruby loads the extension (gems/std/docs/contributors/design.md,
    # "Where the library is found").
    folder = DllFolders.native_folder(
      File.join(File.dirname(File.expand_path(__FILE__)), "std"), "ferro_std", $LOAD_PATH.resolve_feature_path("ferro/std/ferro_std")
    )
    DllFolders.require_load_library(folder)
    DllFolders.for_this_process.add(folder)
  end
end

require "ferro/std/ferro_std"

module Ferro
  module Std
    private_constant :Native
  end
end
