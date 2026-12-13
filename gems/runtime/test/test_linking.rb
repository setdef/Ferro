# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"

# The extension links the shared library and Rust's standard library from
# the folder it loads from, rather than holding copies of its own, so a
# gem that links them later shares the process's one copy of each.
class TestLinking < Minitest::Test
  include RuntimeSuite

  # A copy of the gem's lib folder, without +left_out+ beside the extension.
  private def lib_without(left_out, into)
    FileUtils.cp_r(LIB, into)
    FileUtils.rm(File.join(into, "lib", "ferro", "runtime", left_out)) if left_out
    File.join(into, "lib")
  end

  # On a Windows Ruby without RubyInstaller, loading the gem here put the
  # repository's native folder first on PATH, which the child would inherit
  # and find the left-out library in, so the child's PATH goes without it.
  private def loads_from(lib)
    native = NATIVE.tr("\\", "/")
    path = ENV.fetch("PATH", "").split(File::PATH_SEPARATOR).reject { |entry| entry.tr("\\", "/").casecmp?(native) }
    in_child(%(require "ferro/runtime"; print Ferro::Runtime::RUSTC), lib:, env: { "PATH" => path.join(File::PATH_SEPARATOR) })
  end

  def test_the_gem_loads_with_both_libraries_beside_the_extension
    Dir.mktmpdir("ferro-runtime") do |dir|
      printed, errors, status = loads_from(lib_without(nil, dir))

      assert_predicate status, :success?, errors
      assert_equal Ferro::Runtime::RUSTC, printed
    end
  end

  def test_the_extension_needs_the_shared_library
    Dir.mktmpdir("ferro-runtime") do |dir|
      _, errors, status = loads_from(lib_without(RuntimeSuite.core_library, dir))

      refute_predicate status, :success?
      assert_match(/LoadError/, errors)
    end
  end

  def test_the_extension_needs_rusts_standard_library
    Dir.mktmpdir("ferro-runtime") do |dir|
      _, errors, status = loads_from(lib_without(RuntimeSuite.std_library, dir))

      refute_predicate status, :success?
      assert_match(/LoadError/, errors)
    end
  end
end
