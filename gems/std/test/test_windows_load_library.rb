# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

return unless RbConfig::CONFIG["host_os"].match?(/mingw|mswin/)

require "test_helper"
require "tasks/cargo_output"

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

  # An install builds with whatever compiler the machine has, which may warn
  # where the repository's doesn't, so make goes on; the strict compile fails
  # on the line the compiler prints (tasks/compile.rake).
  def test_a_warning_in_its_source_builds_and_fails_a_strict_compile
    Dir.mktmpdir("ferro-std") do |dir|
      output, status = make_load_library(dir, warning: "static void unused(void) {}")

      assert_predicate status, :success?, output
      assert_match(/load_library\.c:\d+:\d+: warning: /, CargoOutput.warnings(output).join("\n"))
    end
  end

  # Builds the extension in +dir+ as an install does, from a copy of the
  # gem's sources with the line +warning+ added to load_library.c, and answers
  # what make printed and its status.
  private def make_load_library(dir, warning:)
    FileUtils.cp_r(%w[Cargo.toml Cargo.lock ext].map { |name| File.join(ROOT, name) }, dir)
    source = File.join(dir, "ext", "ferro_std")
    File.write(File.join(source, "load_library.c"), "#{warning}\n", mode: "a")
    build = File.join(dir, "build")
    Dir.mkdir(build)
    printed, status = Open3.capture2e(RbConfig.ruby, File.join(source, "extconf.rb"), chdir: build)
    assert_predicate status, :success?, printed
    Open3.capture2e(ENV.fetch("MAKE", "make"), "ferro_std_load_library.#{RbConfig::CONFIG['DLEXT']}", chdir: build)
  end

  def test_what_is_no_path_raises
    assert_raises(TypeError) { Native.load_library(1) }
    assert_raises(ArgumentError) { Native.load_library("C:\\a\0b.dll") }
  end
end
