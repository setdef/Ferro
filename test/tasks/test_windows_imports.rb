# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

require "test_helper"
require_relative "../../tasks/windows_imports"

# Tests the reading of a Windows DLL's import table against DLLs written
# byte by byte (PortableExecutable), on every system.
class TestWindowsImports < Minitest::Test
  private def imports(bytes)
    WindowsImports.new(bytes, "ferro_kdl.so").dlls
  end

  def test_a_64_bit_dll_s_imports_are_the_names_its_table_lists_in_order
    dll = PortableExecutable.dll("aarch64-ucrt-ruby410.dll", "KERNEL32.dll", "libunwind.dll")

    assert_equal %w[aarch64-ucrt-ruby410.dll KERNEL32.dll libunwind.dll], imports(dll)
  end

  def test_a_32_bit_dll_s_imports_are_read_from_its_shorter_optional_header
    assert_equal %w[KERNEL32.dll], imports(PortableExecutable.dll("KERNEL32.dll", pe32_plus: false))
  end

  def test_a_dll_with_no_import_table_imports_nothing
    assert_empty imports(PortableExecutable.dll)
  end

  def test_a_dll_that_lists_no_import_directory_imports_nothing
    assert_empty imports(PortableExecutable.dll("KERNEL32.dll", directories: 1))
  end

  def test_the_imports_are_read_from_a_file
    Dir.mktmpdir("windows_imports") do |dir|
      path = File.join(dir, "ferro_kdl.so")
      File.binwrite(path, PortableExecutable.dll("ntdll.dll"))

      assert_equal %w[ntdll.dll], WindowsImports.of(path)
    end
  end

  def test_a_file_that_is_no_pe_file_is_refused
    error = assert_raises(WindowsImports::Failure) { imports("compiled [] target=unset installed") }

    assert_equal "ferro_kdl.so is not a PE file", error.message
  end

  def test_a_file_with_no_pe_signature_is_refused
    error = assert_raises(WindowsImports::Failure) { imports(["MZ", 0x40, "ELF"].pack("a60Va4")) }

    assert_equal "ferro_kdl.so has no PE signature", error.message
  end

  def test_a_file_that_ends_inside_its_headers_is_refused
    error = assert_raises(WindowsImports::Failure) { imports(PortableExecutable.dll("ntdll.dll")[0, 0x60]) }

    assert_equal "ferro_kdl.so ends before its headers do", error.message
  end

  def test_a_table_at_an_address_no_section_holds_is_refused
    error = assert_raises(WindowsImports::Failure) { imports(PortableExecutable.dll("ntdll.dll", table: 0x5000)) }

    assert_equal "ferro_kdl.so points at 0x5000, which no section holds", error.message
  end
end
