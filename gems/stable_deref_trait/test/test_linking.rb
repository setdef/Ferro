# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# rustc links the extension with the shared library of stable_deref_trait,
# which the gem carries beside it, and with the shared libraries of magnus,
# bytes, rb-sys, and std that ferro-magnus, ferro-bytes, ferro-rb_sys, and
# ferro-std carry. stable_deref_trait has no code, so only a system whose
# linker records such a library makes the extension depend on it
# (gems/stable_deref_trait/docs/contributors/design.md, "What each system
# loads").
class TestLinking < Minitest::Test
  include StableDerefTraitSuite

  # A copy of the gem's lib folder in +into+, without stable_deref_trait's
  # shared library beside the extension where +without_dylib+.
  private def lib_copy(into, without_dylib:)
    FileUtils.cp_r(File.join(ROOT, "lib"), into)
    FileUtils.rm(File.join(into, "lib", "ferro", "stable_deref_trait", StableDerefTraitSuite.dylib)) if without_dylib
    File.join(into, "lib")
  end

  # Loads the gem in a child Ruby from +lib+, and the gems it needs from
  # where they are.
  private def loads_from(lib)
    in_child(%(require "ferro/stable_deref_trait"; print Ferro::StableDerefTrait::VERSION), libs: [lib, *LIBS.drop(1)])
  end

  def test_the_gem_loads_with_stable_deref_trait_beside_the_extension
    Dir.mktmpdir("ferro-stable_deref_trait") do |dir|
      printed, errors, status = loads_from(lib_copy(dir, without_dylib: false))

      assert_predicate status, :success?, errors
      assert_equal Ferro::StableDerefTrait::VERSION, printed
    end
  end

  def test_the_extension_needs_the_library_where_the_linker_records_it
    Dir.mktmpdir("ferro-stable_deref_trait") do |dir|
      _, errors, status = loads_from(lib_copy(dir, without_dylib: true))

      assert_equal !RECORDS_LIBRARY, status.success?, errors
      assert_equal RECORDS_LIBRARY, errors.include?("LoadError"), errors
    end
  end

  def test_the_extension_names_the_library_where_the_linker_records_it
    assert_equal RECORDS_LIBRARY, File.binread(EXTENSION).include?(StableDerefTraitSuite.dylib)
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
  # (gems/stable_deref_trait/docs/contributors/design.md, "Reaching Ruby").
  def test_the_extension_imports_the_library_of_magnus_ferro_magnus_carries
    assert_match(/(?:lib)?ferro_magnus_dylib\.(?:so|dylib|dll)/, File.binread(EXTENSION))
  end
end
