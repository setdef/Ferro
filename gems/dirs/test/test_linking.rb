# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# rustc links the extension with dirs compiled into it, since no other gem
# uses dirs, and with the shared libraries of libc, magnus, bytes, rb-sys,
# and std that ferro-libc, ferro-magnus, ferro-bytes, ferro-rb_sys, and
# ferro-std carry (gems/dirs/docs/contributors/design.md, "The crates").
class TestLinking < Minitest::Test
  include DirsSuite

  # Whether the linker records a library that a library imports nothing
  # from: ld64 on macOS does, and the GNU linkers and Windows' PE imports
  # don't (gems/libc/docs/contributors/design.md, "Where the library is
  # found").
  RECORDS_UNUSED_LIBRARY = RbConfig::CONFIG["host_os"].include?("darwin")

  def test_the_gem_carries_no_shared_library
    libraries = Dir.children(NATIVE).grep(/\.(?:so|dylib|dll|bundle)\z/).grep_v(/\Aferro_dirs\./)

    assert_empty libraries
  end

  def test_the_extension_imports_the_libraries_of_std_and_magnus
    assert_match(/(?:lib)?std-\h+\.(?:so|dylib|dll)/, File.binread(extension))
    assert_match(/(?:lib)?ferro_magnus_dylib\.(?:so|dylib|dll)/, File.binread(extension))
  end

  # libc's library holds no machine code, so only macOS records it.
  def test_the_extension_records_ferro_libc_s_library_where_the_linker_does
    assert_equal RECORDS_UNUSED_LIBRARY, File.binread(extension).match?(/(?:lib)?ferro_libc_dylib\.(?:so|dylib|dll)/)
  end

  private def extension
    $LOADED_FEATURES.find { |path| File.basename(path).start_with?("ferro_dirs.") }
  end
end
