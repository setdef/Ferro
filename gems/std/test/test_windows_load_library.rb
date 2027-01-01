# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

return unless RbConfig::CONFIG["host_os"].match?(/mingw|mswin/)

require "test_helper"

# The call that loads a DLL (ext/ferro_std/load_library.c), which Ruby gives
# any value and any path.
class TestWindowsLoadLibrary < Minitest::Test
  include StdSuite

  Native = Ferro::Std.const_get(:Native)

  # Windows' error codes (winerror.h).
  ERROR_MOD_NOT_FOUND = 126
  ERROR_BAD_EXE_FORMAT = 193

  # The path of +name+ in +dir+, with Windows' separators.
  private def windows_path(dir, name)
    File.join(dir, name).tr("/", "\\")
  end

  def test_a_dll_loads_and_loads_again
    std = windows_path(NATIVE, StdSuite.std_library)

    assert_equal [0, 0], Array.new(2) { Native.load_library(std) }
  end

  # A child loads the DLL, since Windows can't delete one that a process holds.
  def test_a_path_outside_the_system_code_page_loads
    Dir.mktmpdir("ferro-std") do |dir|
      FileUtils.cp_r(LIB, File.join(dir, "\u5bf6\u{1f980}"))
      script = <<~RUBY
        # encoding: UTF-8
        $LOAD_PATH.unshift(File.join(#{dir.dump}, "\\u5bf6\\u{1f980}"))
        require "ferro/std"
        print $LOADED_FEATURES.grep(/ferro_std/).all? { |path| path.include?("\\u5bf6") }
      RUBY
      printed, errors, status = Open3.capture3(UNBUNDLED, RbConfig.ruby, "-", stdin_data: script)

      assert_predicate status, :success?, errors
      assert_equal "true", printed
    end
  end

  def test_a_file_that_does_not_exist_answers_windows_error
    assert_equal ERROR_MOD_NOT_FOUND, Native.load_library(windows_path(NATIVE, "missing.dll"))
  end

  def test_a_file_that_is_no_dll_answers_windows_error
    Dir.mktmpdir("ferro-std") do |dir|
      File.write(File.join(dir, "text.dll"), "text")

      assert_equal ERROR_BAD_EXE_FORMAT, Native.load_library(windows_path(dir, "text.dll"))
    end
  end

  def test_bytes_that_are_no_utf8_answer_windows_error
    refute_equal 0, Native.load_library("C:\\\xff.dll".b)
  end

  def test_what_is_no_path_raises
    assert_raises(TypeError) { Native.load_library(1) }
    assert_raises(ArgumentError) { Native.load_library("C:\\a\0b.dll") }
  end
end
