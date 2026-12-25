# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"

# rustc links the extension with bytes's shared library, which the gem
# carries beside it, rather than with a copy of bytes inside the extension,
# and with the shared libraries of rb-sys and std that ferro-rb_sys and
# ferro-std carry.
class TestLinking < Minitest::Test
  include BytesSuite

  # A copy of the gem's lib folder in +into+, without bytes's shared library
  # beside the extension where +without_dylib+.
  private def lib_copy(into, without_dylib:)
    FileUtils.cp_r(File.join(ROOT, "lib"), into)
    FileUtils.rm(File.join(into, "lib", "ferro", "bytes", BytesSuite.dylib)) if without_dylib
    File.join(into, "lib")
  end

  # Loads the gem in a child Ruby from +lib+, and the gems it needs from
  # where they are.
  private def loads_from(lib)
    in_child(%(require "ferro/bytes"; print Ferro::Bytes::VERSION), libs: [lib, *LIBS.drop(1)],
      env: { "PATH" => BytesSuite.path_without_native })
  end

  def test_the_gem_loads_with_bytes_beside_the_extension
    Dir.mktmpdir("ferro-bytes") do |dir|
      printed, errors, status = loads_from(lib_copy(dir, without_dylib: false))

      assert_predicate status, :success?, errors
      assert_equal Ferro::Bytes::VERSION, printed
    end
  end

  def test_the_extension_needs_bytes_beside_it
    Dir.mktmpdir("ferro-bytes") do |dir|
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
