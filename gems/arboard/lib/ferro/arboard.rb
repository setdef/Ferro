# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

# The extension and arboard's shared library run on the shared library of std
# that ferro-std puts in the process, and on those of rb-sys, bytes, magnus, and each crate arboard
# shares with another gem, which the gem of that crate puts there, each after
# the ones it is built on. The gem of a crate that only some systems use loads
# nothing on the others.
require "ferro/std"
require "ferro/rb_sys"
require "ferro/bytes"
require "ferro/magnus"
require "ferro/bitflags"
require "ferro/cfg_if"
require "ferro/num_traits"
require "ferro/log"
require "ferro/percent_encoding"
require "ferro/memchr"
require "ferro/thiserror"
require "ferro/libc"
require "ferro/smallvec"
require "ferro/crossbeam_utils"
require "ferro/either"
require "ferro/image"
require "ferro/windows_link"
require "ferro/windows_sys"
require "ferro/rustix"
require "ferro/x11rb"
require "ferro/parking_lot"
require "ferro/objc2"
require "ferro/block2"
require "ferro/dispatch2"
require "ferro/objc2_core_foundation"
require "ferro/objc2_foundation"
require "ferro/objc2_core_graphics"
require "ferro/objc2_uniform_type_identifiers"
require "ferro/objc2_app_kit"
require_relative "arboard/version"

module Ferro
  module Arboard
    # Windows finds the DLL the extension imports, arboard's, only in a folder
    # added to its DLL search, so the extension's folder goes there before
    # Ruby loads the extension, by the means ferro-std uses for its own
    # (gems/arboard/docs/contributors/design.md, "Where the library is found").
    dll_folders = Ferro::Std.const_get(:DllFolders)
    dll_folders.for_this_process.add(
      dll_folders.native_folder(
        File.join(File.dirname(File.expand_path(__FILE__)), "arboard"), "ferro_arboard", $LOAD_PATH.resolve_feature_path("ferro/arboard/ferro_arboard")
      )
    )
  end
end

require "ferro/arboard/ferro_arboard"
require_relative "arboard/error"
require_relative "arboard/internal/identity"
require_relative "arboard/internal/data_members"
require_relative "arboard/image_data"
require_relative "arboard/get"
require_relative "arboard/set"
require_relative "arboard/clear"
require_relative "arboard/clipboard"
require_relative "arboard/linux"
require_relative "arboard/apple"
require_relative "arboard/windows"

module Ferro
  module Arboard
    FEATURES = Native.features.map(&:-@).freeze

    private_constant :PLATFORM, :Native
  end
end

module Ferro
  module Arboard
    DataMembers.resolve
    private_constant :DataMembers
  end
end
