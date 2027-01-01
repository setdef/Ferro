# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"
require_relative "../../tasks/cargo_output"

# Tests which lines of a build's output the gate takes for a warning and
# fails on.
class TestCargoOutput < Minitest::Test
  def test_a_warning_of_cargos_and_rustcs
    output = "warning: unused manifest key\n\e[1m\e[33mwarning[E0602]\e[0m: unknown lint\n"

    assert_equal ["warning: unused manifest key", "warning[E0602]: unknown lint"], CargoOutput.warnings(output)
  end

  def test_a_warning_of_a_c_compiler_in_a_file
    output = "C:/a b/load_library.c:12:3: warning: unused variable 'x' [-Wunused-variable]\n"

    assert_equal [output.chomp], CargoOutput.warnings(output)
  end

  def test_a_warning_of_a_c_compiler_about_its_arguments
    output = <<~OUTPUT
      clang: warning: argument unused during compilation: '-s' [-Wunused-command-line-argument]
      x86_64-w64-mingw32-clang: warning: argument unused during compilation: '-s'
      cc1: warning: command-line option '-x' is valid for C++ but not for C
    OUTPUT

    assert_equal output.lines(chomp: true), CargoOutput.warnings(output)
  end

  def test_what_goes_with_a_c_compilers_warning_is_no_second_one
    output = <<~OUTPUT
      load_library.c:12:3: note: declared here
      1 warning generated.
      compiling load_library.c
    OUTPUT

    assert_empty CargoOutput.warnings(output)
  end
end
