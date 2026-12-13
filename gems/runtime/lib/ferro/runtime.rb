# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "rbconfig"
require_relative "runtime/version"
require_relative "runtime/internal/dll_folders"

module Ferro
  module Runtime
    private_constant :DllFolders

    DLL_FOLDERS = DllFolders.for_this_process
    private_constant :DLL_FOLDERS

    def self.add_dll_directory(folder)
      DLL_FOLDERS.add(folder)
    end
  end
end

Ferro::Runtime.add_dll_directory(
  Ferro::Runtime.const_get(:DllFolders).native_folder(
    File.join(File.dirname(File.expand_path(__FILE__)), "runtime"), $LOAD_PATH.resolve_feature_path("ferro/runtime/ferro_runtime")
  )
)
require "ferro/runtime/ferro_runtime"
