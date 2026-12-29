# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require_relative "parking_lot/version"

# Only the Ferro gems on Linux and Windows use parking_lot, so extconf.rb
# builds the extension there alone, and everywhere else the gem is its module
# and no more: a gem that needs it on Linux and Windows requires it on every
# system, with no condition of its own
# (docs/contributors/design/repository.md, "A crate that only some systems
# use").
if RbConfig::CONFIG["host_os"].match?(/linux|mingw|mswin/)
  # The extension and parking_lot's shared library run on the shared library
  # of std that ferro-std puts in the process, the extension on the ones of
  # rb-sys, bytes, and magnus, and parking_lot's library on the ones of
  # cfg-if, smallvec, libc, and windows-link, which the gems required here put
  # there.
  require "ferro/std"
  require "ferro/rb_sys"
  require "ferro/bytes"
  require "ferro/magnus"
  require "ferro/cfg_if"
  require "ferro/smallvec"
  require "ferro/libc"
  require "ferro/windows_link"
  # Windows finds the DLL the extension imports, parking_lot's, only in a
  # folder added to its DLL search, so the extension's folder goes there
  # before Ruby loads the extension, by the means ferro-std uses for its own
  # (gems/parking_lot/docs/contributors/design.md, "Where the library is
  # found").
  dll_folders = Ferro::Std.const_get(:DllFolders)
  dll_folders.for_this_process.add(
    dll_folders.native_folder(
      File.join(File.dirname(File.expand_path(__FILE__)), "parking_lot"), "ferro_parking_lot",
      $LOAD_PATH.resolve_feature_path("ferro/parking_lot/ferro_parking_lot")
    )
  )
  require "ferro/parking_lot/ferro_parking_lot"

  Ferro::ParkingLot.private_constant :Native
end
