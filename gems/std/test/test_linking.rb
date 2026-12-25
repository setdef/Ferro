# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# rustc links the extension with std's shared library, which the gem
# carries beside it, rather than with a copy of std inside the extension.
class TestLinking < Minitest::Test
  include StdSuite

  # A copy of the gem's lib folder in +into+, without std's shared library
  # beside the extension where +without_std+.
  private def lib_copy(into, without_std:)
    FileUtils.cp_r(LIB, into)
    FileUtils.rm(File.join(into, "lib", "ferro", "std", StdSuite.std_library)) if without_std
    File.join(into, "lib")
  end

  private def loads_from(lib)
    script = %($LOAD_PATH.unshift(#{lib.dump}); require "ferro/std"; print Ferro::Std::VERSION)
    in_child(script, env: { "PATH" => StdSuite.path_without_native })
  end

  def test_the_gem_loads_with_std_beside_the_extension
    Dir.mktmpdir("ferro-std") do |dir|
      printed, errors, status = loads_from(lib_copy(dir, without_std: false))

      assert_predicate status, :success?, errors
      assert_equal Ferro::Std::VERSION, printed
    end
  end

  def test_the_extension_needs_std_beside_it
    Dir.mktmpdir("ferro-std") do |dir|
      _, errors, status = loads_from(lib_copy(dir, without_std: true))

      refute_predicate status, :success?
      assert_match(/LoadError/, errors)
    end
  end
end
