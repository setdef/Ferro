# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# rustc links the extension with serde's shared library, which
# the gem carries beside it, rather than with a copy of serde
# inside the extension, and with the shared libraries of magnus, bytes,
# rb-sys, and std that ferro-magnus, ferro-bytes, ferro-rb_sys, and
# ferro-std carry.
class TestLinking < Minitest::Test
  include SerdeSuite

  # A copy of the gem's lib folder in +into+, without serde's
  # shared library beside the extension where +without_dylib+.
  private def lib_copy(into, without_dylib:)
    FileUtils.cp_r(File.join(ROOT, "lib"), into)
    FileUtils.rm(File.join(into, "lib", "ferro", "serde", SerdeSuite.dylib)) if without_dylib
    File.join(into, "lib")
  end

  # Loads the gem in a child Ruby from +lib+, and the gems it needs from
  # where they are.
  private def loads_from(lib)
    in_child(%(require "ferro/serde"; print Ferro::Serde::VERSION), libs: [lib, *LIBS.drop(1)],
      env: { "PATH" => SerdeSuite.path_without_native })
  end

  def test_the_gem_loads_with_serde_beside_the_extension
    Dir.mktmpdir("ferro-serde") do |dir|
      printed, errors, status = loads_from(lib_copy(dir, without_dylib: false))

      assert_predicate status, :success?, errors
      assert_equal Ferro::Serde::VERSION, printed
    end
  end

  def test_the_extension_needs_serde_beside_it
    Dir.mktmpdir("ferro-serde") do |dir|
      _, errors, status = loads_from(lib_copy(dir, without_dylib: true))

      refute_predicate status, :success?
      assert_match(/LoadError/, errors)
    end
  end

  # serde's library takes serde_core from ferro-serde_core's library, and its
  # own code calls none of serde_core's, so only macOS's linker records that
  # library as one it needs.
  def test_the_library_of_serde_records_the_library_of_serde_core_where_the_linker_does
    recorded = File.binread(File.join(NATIVE, SerdeSuite.dylib)).match?(/ferro_serde_core_dylib\.dylib/)

    assert_equal RbConfig::CONFIG["host_os"].include?("darwin"), recorded
  end

  # The gem imports the shared libraries of std, rb-sys, bytes, magnus, and
  # serde_core by name, which the gems that hold them carry and
  # the gem doesn't.
  def test_the_gem_carries_no_library_of_another_gem
    refute(Dir.children(NATIVE).any? do |name|
      name.match?(/\A(?:lib)?(?:std-\h+|ferro_rb_sys_dylib|ferro_bytes_dylib|ferro_magnus_dylib|ferro_serde_core_dylib)\./)
    end)
  end

  # The extension reaches Ruby through magnus, whose code it imports from
  # ferro-magnus's library, by that library's file name
  # (gems/serde/docs/contributors/design.md, "Reaching Ruby").
  def test_the_extension_imports_the_library_of_magnus_ferro_magnus_carries
    extension = $LOADED_FEATURES.find { |path| File.basename(path).start_with?("ferro_serde.") }

    assert_match(/(?:lib)?ferro_magnus_dylib\.(?:so|dylib|dll)/, File.binread(extension))
  end
end
