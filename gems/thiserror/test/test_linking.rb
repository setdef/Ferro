# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# rustc links the extension with thiserror's shared library, which the gem
# carries beside it, and with the shared libraries of magnus, bytes, rb-sys,
# and std that ferro-magnus, ferro-bytes, ferro-rb_sys, and ferro-std carry.
# The extension imports nothing from thiserror's library, which holds no
# machine code, so whether the loader asks for the library depends on the
# system (gems/thiserror/docs/contributors/design.md, "Where the library is
# found").
class TestLinking < Minitest::Test
  include ThiserrorSuite

  # A copy of the gem's lib folder in +into+, without thiserror's
  # shared library beside the extension where +without_dylib+.
  private def lib_copy(into, without_dylib:)
    FileUtils.cp_r(File.join(ROOT, "lib"), into)
    FileUtils.rm(File.join(into, "lib", "ferro", "thiserror", ThiserrorSuite.dylib)) if without_dylib
    File.join(into, "lib")
  end

  # Loads the gem in a child Ruby from +lib+, and the gems it needs from
  # where they are.
  private def loads_from(lib)
    in_child(%(require "ferro/thiserror"; print Ferro::Thiserror::VERSION), libs: [lib, *LIBS.drop(1)])
  end

  def test_the_gem_loads_with_thiserror_beside_the_extension
    Dir.mktmpdir("ferro-thiserror") do |dir|
      printed, errors, status = loads_from(lib_copy(dir, without_dylib: false))

      assert_predicate status, :success?, errors
      assert_equal Ferro::Thiserror::VERSION, printed
    end
  end

  # macOS records the library in the extension, so loading the extension
  # without it fails. Linux and Windows record nothing of it.
  def test_the_extension_needs_thiserror_beside_it_where_the_linker_records_it
    Dir.mktmpdir("ferro-thiserror") do |dir|
      _, errors, status = loads_from(lib_copy(dir, without_dylib: true))

      assert_equal !RECORDS_UNUSED_LIBRARY, status.success?, errors
      assert_equal RECORDS_UNUSED_LIBRARY, errors.include?("LoadError"), errors
    end
  end

  # No DLL imports thiserror's library, so the gem doesn't give its folder to
  # ferro-std's DllFolders, which loads the DLLs in the folders it is given
  # (gems/std/docs/contributors/design.md, "A gem that uses ferro-std"). The
  # gems it needs give theirs first.
  def test_loading_the_gem_gives_dll_folders_no_folder
    script = <<~RUBY
      require "ferro/magnus"
      added = []
      record = Module.new { define_method(:add) { |folder| added << folder } }
      Ferro::Std.const_get(:DllFolders).prepend(record)
      require "ferro/thiserror"
      print added.size
    RUBY

    printed, errors, status = in_child(script)

    assert_predicate status, :success?, errors
    assert_equal "0", printed
  end

  # A Linux loader searches the run-time search path of what imports a
  # library, and nothing on Linux imports thiserror's.
  def test_the_extension_has_no_run_time_search_path_of_its_own_folder
    refute_includes File.binread(extension), "$ORIGIN"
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
  # (gems/thiserror/docs/contributors/design.md, "Reaching Ruby").
  def test_the_extension_imports_the_library_of_magnus_ferro_magnus_carries
    assert_match(/(?:lib)?ferro_magnus_dylib\.(?:so|dylib|dll)/, File.binread(extension))
  end

  private def extension
    $LOADED_FEATURES.find { |path| File.basename(path).start_with?("ferro_thiserror.") }
  end
end
