# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Unicode-3.0
#++

require "test_helper"

# rustc links the extension with icu_properties's shared library, which the
# gem carries beside it, rather than with a copy of icu_properties inside the
# extension, and with the shared libraries of magnus, bytes, rb-sys, and std that
# ferro-magnus, ferro-bytes, ferro-rb_sys, and ferro-std carry.
class TestLinking < Minitest::Test
  include IcuPropertiesSuite

  # A copy of the gem's lib folder in +into+, without icu_properties's shared
  # library beside the extension where +without_dylib+.
  private def lib_copy(into, without_dylib:)
    FileUtils.cp_r(File.join(ROOT, "lib"), into)
    FileUtils.rm(File.join(into, "lib", "ferro", "icu_properties", IcuPropertiesSuite.dylib)) if without_dylib
    File.join(into, "lib")
  end

  # Loads the gem in a child Ruby from +lib+, and the gems it needs from
  # where they are.
  private def loads_from(lib)
    in_child(%(require "ferro/icu_properties"; print Ferro::IcuProperties::VERSION), libs: [lib, *LIBS.drop(1)],
      env: { "PATH" => IcuPropertiesSuite.path_without_native })
  end

  def test_the_gem_loads_with_icu_properties_beside_the_extension
    Dir.mktmpdir("ferro-icu_properties") do |dir|
      printed, errors, status = loads_from(lib_copy(dir, without_dylib: false))

      assert_predicate status, :success?, errors
      assert_equal Ferro::IcuProperties::VERSION, printed
    end
  end

  # The extension refers to CodePointSetData::new_for_ecma262 in the library,
  # so every system's loader asks for it.
  def test_the_extension_needs_icu_properties_beside_it
    Dir.mktmpdir("ferro-icu_properties") do |dir|
      _, errors, status = loads_from(lib_copy(dir, without_dylib: true))

      refute_predicate status, :success?
      assert_match(/LoadError/, errors)
    end
  end

  # The extension imports the shared libraries of std, rb-sys, bytes, and
  # magnus by name, which ferro-std, ferro-rb_sys, ferro-bytes, and
  # ferro-magnus carry, and icu_properties's library takes the crates it
  # uses from their gems' libraries, so the gem carries none of them.
  def test_the_gem_carries_no_library_of_another_gem
    others = /(?:std-\h+|ferro_(?:rb_sys|bytes|magnus|stable_deref_trait|zerofrom|yoke|zerovec|tinystr|litemap|writeable|zerotrie|icu_locale_core|potential_utf|utf8_iter|icu_collections|icu_provider|icu_properties_data)_dylib)\./

    refute(Dir.children(NATIVE).any? { |name| name.match?(/\A(?:lib)?#{others}/) })
  end

  # The extension reaches Ruby through magnus, whose code it imports from
  # ferro-magnus's library, by that library's file name
  # (gems/icu_properties/docs/contributors/design.md, "Reaching Ruby").
  def test_the_extension_imports_the_library_of_magnus_ferro_magnus_carries
    extension = $LOADED_FEATURES.find { |path| File.basename(path).start_with?("ferro_icu_properties.") }

    assert_match(/(?:lib)?ferro_magnus_dylib\.(?:so|dylib|dll)/, File.binread(extension))
  end
end
