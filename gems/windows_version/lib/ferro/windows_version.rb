# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require_relative "windows_version/version"

# Only the Ferro gems on Windows use windows-version, so extconf.rb builds the
# extension there alone, and everywhere else the gem is its module and no
# more: a gem that needs it on Windows requires it on every system, with no
# condition of its own (docs/contributors/design/repository.md, "A crate
# that only some systems use").
if RbConfig::CONFIG["host_os"].match?(/mingw|mswin/)
  # The extension and windows-version's shared library run on the shared library
  # of std that ferro-std puts in the process, and the extension on the ones
  # of rb-sys, bytes, and magnus that ferro-rb_sys, ferro-bytes, and
  # ferro-magnus put there.
  require "ferro/std"
  require "ferro/rb_sys"
  require "ferro/bytes"
  require "ferro/magnus"
  require "ferro/windows_link"
  # Windows finds the DLL the extension imports, windows-version's, only in a
  # folder added to its DLL search, so the extension's folder goes there
  # before Ruby loads the extension, by the means ferro-std uses for its own
  # (gems/windows_version/docs/contributors/design.md, "Where the library is
  # found").
  dll_folders = Ferro::Std.const_get(:DllFolders)
  dll_folders.for_this_process.add(
    dll_folders.native_folder(
      File.join(File.dirname(File.expand_path(__FILE__)), "windows_version"), "ferro_windows_version",
      $LOAD_PATH.resolve_feature_path("ferro/windows_version/ferro_windows_version")
    )
  )
  require "ferro/windows_version/ferro_windows_version"

  Ferro::WindowsVersion.private_constant :Native
end
