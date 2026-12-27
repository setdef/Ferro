# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

# The extension and proc_macro2's shared library run on the shared
# library of std that ferro-std puts in the process, and the extension on
# the ones of rb-sys, bytes, magnus, and unicode-ident that ferro-rb_sys,
# ferro-bytes, ferro-magnus, and ferro-unicode_ident put there.
require "ferro/std"
require "ferro/rb_sys"
require "ferro/bytes"
require "ferro/magnus"
require "ferro/unicode_ident"
require_relative "proc_macro2/version"

module Ferro
  module ProcMacro2
    # Windows finds the DLL the extension imports, proc_macro2's,
    # only in a folder added to its DLL search, so the extension's folder
    # goes there before Ruby loads the extension, by the means ferro-std
    # uses for its own (gems/proc_macro2/docs/contributors/design.md,
    # "Where the library is found").
    dll_folders = Ferro::Std.const_get(:DllFolders)
    dll_folders.for_this_process.add(
      dll_folders.native_folder(
        File.join(File.dirname(File.expand_path(__FILE__)), "proc_macro2"), "ferro_proc_macro2",
        $LOAD_PATH.resolve_feature_path("ferro/proc_macro2/ferro_proc_macro2")
      )
    )
  end
end

require "ferro/proc_macro2/ferro_proc_macro2"

module Ferro
  module ProcMacro2
    private_constant :Native
  end
end
