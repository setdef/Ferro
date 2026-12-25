# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Unicode-3.0
#++

# The extension and zerofrom's shared library run on the shared library of
# std that ferro-std puts in the process, and the extension on the ones of
# rb-sys, bytes, and magnus that ferro-rb_sys, ferro-bytes, and
# ferro-magnus put there.
require "ferro/std"
require "ferro/rb_sys"
require "ferro/bytes"
require "ferro/magnus"
require_relative "zerofrom/version"

module Ferro
  module Zerofrom
    # Windows finds a DLL that another imports only in a folder added to its
    # DLL search, so the extension's folder, which holds zerofrom's library,
    # goes there before Ruby loads the extension, by the means ferro-std uses
    # for its own (gems/zerofrom/docs/contributors/design.md, "Where the
    # library is found").
    dll_folders = Ferro::Std.const_get(:DllFolders)
    dll_folders.for_this_process.add(
      dll_folders.native_folder(
        File.join(File.dirname(File.expand_path(__FILE__)), "zerofrom"), "ferro_zerofrom",
        $LOAD_PATH.resolve_feature_path("ferro/zerofrom/ferro_zerofrom")
      )
    )
  end
end

require "ferro/zerofrom/ferro_zerofrom"

module Ferro
  module Zerofrom
    private_constant :Native
  end
end
