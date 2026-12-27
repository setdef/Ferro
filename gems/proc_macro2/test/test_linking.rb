# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# rustc links the extension with proc_macro2's shared library, which
# the gem carries beside it, rather than with a copy of proc_macro2
# inside the extension, and with the shared libraries of magnus, bytes,
# rb-sys, and std that ferro-magnus, ferro-bytes, ferro-rb_sys, and
# ferro-std carry.
class TestLinking < Minitest::Test
  include ProcMacro2Suite

  # A copy of the gem's lib folder in +into+, without proc_macro2's
  # shared library beside the extension where +without_dylib+.
  private def lib_copy(into, without_dylib:)
    FileUtils.cp_r(File.join(ROOT, "lib"), into)
    FileUtils.rm(File.join(into, "lib", "ferro", "proc_macro2", ProcMacro2Suite.dylib)) if without_dylib
    File.join(into, "lib")
  end

  # Loads the gem in a child Ruby from +lib+, and the gems it needs from
  # where they are.
  private def loads_from(lib)
    in_child(%(require "ferro/proc_macro2"; print Ferro::ProcMacro2::VERSION), libs: [lib, *LIBS.drop(1)],
      env: { "PATH" => ProcMacro2Suite.path_without_native })
  end

  def test_the_gem_loads_with_proc_macro2_beside_the_extension
    Dir.mktmpdir("ferro-proc_macro2") do |dir|
      printed, errors, status = loads_from(lib_copy(dir, without_dylib: false))

      assert_predicate status, :success?, errors
      assert_equal Ferro::ProcMacro2::VERSION, printed
    end
  end

  def test_the_extension_needs_proc_macro2_beside_it
    Dir.mktmpdir("ferro-proc_macro2") do |dir|
      _, errors, status = loads_from(lib_copy(dir, without_dylib: true))

      refute_predicate status, :success?
      assert_match(/LoadError/, errors)
    end
  end

  # The extension imports the shared libraries of std, rb-sys, bytes, and
  # magnus by name, and proc-macro2's library that of unicode-ident, which
  # ferro-std, ferro-rb_sys, ferro-bytes, ferro-magnus, and
  # ferro-unicode_ident carry and the gem doesn't.
  def test_the_gem_carries_no_std_rb_sys_bytes_magnus_or_unicode_ident
    refute(Dir.children(NATIVE).any? do |name|
      name.match?(/\A(?:lib)?(?:std-\h+|ferro_rb_sys_dylib|ferro_bytes_dylib|ferro_magnus_dylib|ferro_unicode_ident_dylib)\./)
    end)
  end

  # The extension reaches Ruby through magnus, whose code it imports from
  # ferro-magnus's library, by that library's file name
  # (gems/proc_macro2/docs/contributors/design.md, "Reaching Ruby").
  def test_the_extension_imports_the_library_of_magnus_ferro_magnus_carries
    extension = $LOADED_FEATURES.find { |path| File.basename(path).start_with?("ferro_proc_macro2.") }

    assert_match(/(?:lib)?ferro_magnus_dylib\.(?:so|dylib|dll)/, File.binread(extension))
  end
end
