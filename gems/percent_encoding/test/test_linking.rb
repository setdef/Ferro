# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# rustc links the extension with percent-encoding's shared library, which
# the gem carries beside it, rather than with a copy of percent-encoding
# inside the extension, and with the shared libraries of rb-sys and std
# that ferro-rb_sys and ferro-std carry.
class TestLinking < Minitest::Test
  include PercentEncodingSuite

  # A copy of the gem's lib folder in +into+, without percent-encoding's
  # shared library beside the extension where +without_dylib+.
  private def lib_copy(into, without_dylib:)
    FileUtils.cp_r(File.join(ROOT, "lib"), into)
    FileUtils.rm(File.join(into, "lib", "ferro", "percent_encoding", PercentEncodingSuite.dylib)) if without_dylib
    File.join(into, "lib")
  end

  # Loads the gem in a child Ruby from +lib+, and the gems it needs from
  # where they are.
  private def loads_from(lib)
    in_child(%(require "ferro/percent_encoding"; print Ferro::PercentEncoding::VERSION), libs: [lib, *LIBS.drop(1)],
      env: { "PATH" => PercentEncodingSuite.path_without_native })
  end

  def test_the_gem_loads_with_percent_encoding_beside_the_extension
    Dir.mktmpdir("ferro-percent_encoding") do |dir|
      printed, errors, status = loads_from(lib_copy(dir, without_dylib: false))

      assert_predicate status, :success?, errors
      assert_equal Ferro::PercentEncoding::VERSION, printed
    end
  end

  def test_the_extension_needs_percent_encoding_beside_it
    Dir.mktmpdir("ferro-percent_encoding") do |dir|
      _, errors, status = loads_from(lib_copy(dir, without_dylib: true))

      refute_predicate status, :success?
      assert_match(/LoadError/, errors)
    end
  end

  # The extension imports std's and rb-sys's shared libraries by name, which
  # ferro-std and ferro-rb_sys carry and the gem doesn't.
  def test_the_gem_carries_no_std_and_no_rb_sys
    refute(Dir.children(NATIVE).any? { |name| name.match?(/\A(?:lib)?(?:std-\h+|ferro_rb_sys_dylib)\./) })
  end
end
