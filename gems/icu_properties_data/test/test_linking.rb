# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Unicode-3.0
#++

require "test_helper"

# The extension refers to icu_properties_data's shared library, which the gem
# carries beside it, and imports nothing from it, so only a linker that
# records such a library makes loading the extension load it. The extension
# links the shared libraries of magnus, bytes, rb-sys, and std that
# ferro-magnus, ferro-bytes, ferro-rb_sys, and ferro-std carry.
class TestLinking < Minitest::Test
  include IcuPropertiesDataSuite

  # A copy of the gem's lib folder in +into+, without icu_properties_data's
  # shared library beside the extension where +without_dylib+.
  private def lib_copy(into, without_dylib:)
    FileUtils.cp_r(File.join(ROOT, "lib"), into)
    FileUtils.rm(File.join(into, "lib", "ferro", "icu_properties_data", IcuPropertiesDataSuite.dylib)) if without_dylib
    File.join(into, "lib")
  end

  # Loads the gem in a child Ruby from +lib+, and the gems it needs from
  # where they are.
  private def loads_from(lib)
    in_child(%(require "ferro/icu_properties_data"; print Ferro::IcuPropertiesData::VERSION), libs: [lib, *LIBS.drop(1)])
  end

  def test_the_gem_loads_with_icu_properties_data_beside_the_extension
    Dir.mktmpdir("ferro-icu_properties_data") do |dir|
      printed, errors, status = loads_from(lib_copy(dir, without_dylib: false))

      assert_predicate status, :success?, errors
      assert_equal Ferro::IcuPropertiesData::VERSION, printed
    end
  end

  def test_the_extension_needs_icu_properties_data_beside_it_only_where_the_linker_records_it
    Dir.mktmpdir("ferro-icu_properties_data") do |dir|
      _, errors, status = loads_from(lib_copy(dir, without_dylib: true))

      assert_equal !RECORDS_UNUSED_LIBRARY, status.success?, errors
      assert_equal RECORDS_UNUSED_LIBRARY, errors.include?("LoadError"), errors
    end
  end

  def test_the_gem_carries_the_library_of_icu_properties_data
    assert_match IcuPropertiesDataSuite::DYLIB, IcuPropertiesDataSuite.dylib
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
  # (gems/icu_properties_data/docs/contributors/design.md, "Reaching Ruby").
  def test_the_extension_imports_the_library_of_magnus_ferro_magnus_carries
    assert_match(/(?:lib)?ferro_magnus_dylib\.(?:so|dylib|dll)/, File.binread(extension))
  end

  private def extension
    $LOADED_FEATURES.find { |path| File.basename(path).start_with?("ferro_icu_properties_data.") }
  end
end
