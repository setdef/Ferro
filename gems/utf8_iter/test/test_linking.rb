# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# rustc links the extension with utf8_iter's shared library, which
# the gem carries beside it, rather than with a copy of utf8_iter
# inside the extension, and with the shared libraries of magnus, bytes,
# rb-sys, and std that ferro-magnus, ferro-bytes, ferro-rb_sys, and
# ferro-std carry.
class TestLinking < Minitest::Test
  include Utf8IterSuite

  # A copy of the gem's lib folder in +into+, without utf8_iter's
  # shared library beside the extension where +without_dylib+.
  private def lib_copy(into, without_dylib:)
    FileUtils.cp_r(File.join(ROOT, "lib"), into)
    FileUtils.rm(File.join(into, "lib", "ferro", "utf8_iter", Utf8IterSuite.dylib)) if without_dylib
    File.join(into, "lib")
  end

  # Loads the gem in a child Ruby from +lib+, and the gems it needs from
  # where they are.
  private def loads_from(lib)
    in_child(%(require "ferro/utf8_iter"; print Ferro::Utf8Iter::VERSION), libs: [lib, *LIBS.drop(1)],
      env: { "PATH" => Utf8IterSuite.path_without_native })
  end

  def test_the_gem_loads_with_utf8_iter_beside_the_extension
    Dir.mktmpdir("ferro-utf8_iter") do |dir|
      printed, errors, status = loads_from(lib_copy(dir, without_dylib: false))

      assert_predicate status, :success?, errors
      assert_equal Ferro::Utf8Iter::VERSION, printed
    end
  end

  def test_the_extension_needs_utf8_iter_beside_it
    Dir.mktmpdir("ferro-utf8_iter") do |dir|
      _, errors, status = loads_from(lib_copy(dir, without_dylib: true))

      refute_predicate status, :success?
      assert_match(/LoadError/, errors)
    end
  end

  # The extension imports the shared libraries of std, rb-sys, bytes, and
  # magnus by name, which ferro-std, ferro-rb_sys, ferro-bytes, and
  # ferro-magnus carry and the gem doesn't.
  def test_the_gem_carries_no_std_rb_sys_bytes_or_magnus
    refute(Dir.children(NATIVE).any? do |name|
      name.match?(/\A(?:lib)?(?:std-\h+|ferro_rb_sys_dylib|ferro_bytes_dylib|ferro_magnus_dylib)\./)
    end)
  end

  # The extension reaches Ruby through magnus, whose code it imports from
  # ferro-magnus's library, by that library's file name
  # (gems/utf8_iter/docs/contributors/design.md, "Reaching Ruby").
  def test_the_extension_imports_the_library_of_magnus_ferro_magnus_carries
    extension = $LOADED_FEATURES.find { |path| File.basename(path).start_with?("ferro_utf8_iter.") }

    assert_match(/(?:lib)?ferro_magnus_dylib\.(?:so|dylib|dll)/, File.binread(extension))
  end
end
