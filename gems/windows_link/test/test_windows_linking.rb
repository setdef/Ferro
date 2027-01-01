# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

return unless RbConfig::CONFIG["host_os"].match?(/mingw|mswin/)

require "test_helper"

# rustc links the extension with windows-link's shared library, which the gem
# carries beside it, and with the shared libraries of magnus, bytes, rb-sys,
# and std that ferro-magnus, ferro-bytes, ferro-rb_sys, and ferro-std carry.
# The extension imports nothing from windows-link's library, which holds no
# machine code, so Windows doesn't load it
# (gems/windows_link/docs/contributors/design.md, "Where the library is
# found").
class TestWindowsLinking < Minitest::Test
  include WindowsLinkSuite

  def test_the_build_puts_windows_link_beside_the_extension
    assert_includes Dir.children(NATIVE), DYLIB
  end

  # A copy of the gem's lib folder in +into+, without windows-link's shared
  # library beside the extension.
  private def lib_without_dylib(into)
    FileUtils.cp_r(File.join(ROOT, "lib"), into)
    FileUtils.rm(File.join(into, "lib", "ferro", "windows_link", DYLIB))
    File.join(into, "lib")
  end

  def test_the_extension_loads_without_the_library_it_imports_nothing_from
    Dir.mktmpdir("ferro-windows_link") do |dir|
      script = %(require "ferro/windows_link"; print Ferro::WindowsLink::VERSION)
      printed, errors, status = in_child(script, libs: [lib_without_dylib(dir), *LIBS.drop(1)])

      assert_predicate status, :success?, errors
      assert_equal Ferro::WindowsLink::VERSION, printed
    end
  end

  # No DLL imports windows-link's library, so the gem doesn't give its folder
  # to ferro-std's DllFolders, which loads the DLLs in the folders it is given
  # (gems/std/docs/contributors/design.md, "A gem that uses ferro-std"). The
  # gems it needs give theirs first.
  def test_loading_the_gem_gives_dll_folders_no_folder
    script = <<~RUBY
      require "ferro/magnus"
      added = []
      record = Module.new { define_method(:add) { |folder| added << folder } }
      Ferro::Std.const_get(:DllFolders).prepend(record)
      require "ferro/windows_link"
      print added.size
    RUBY

    printed, errors, status = in_child(script)

    assert_predicate status, :success?, errors
    assert_equal "0", printed
  end

  # The extension imports the shared libraries of std, rb-sys, bytes, and
  # magnus by name, which ferro-std, ferro-rb_sys, ferro-bytes, and
  # ferro-magnus carry and the gem doesn't.
  def test_the_gem_carries_no_std_rb_sys_bytes_or_magnus
    refute(Dir.children(NATIVE).any? do |name|
      name.match?(/\A(?:std-\h+|ferro_rb_sys_dylib|ferro_bytes_dylib|ferro_magnus_dylib)\./)
    end)
  end

  # The extension reaches Ruby through magnus, whose code it imports from
  # ferro-magnus's library, by that library's file name
  # (gems/windows_link/docs/contributors/design.md, "Reaching Ruby").
  def test_the_extension_imports_the_library_of_magnus_ferro_magnus_carries
    extension = $LOADED_FEATURES.find { |path| File.basename(path).start_with?("ferro_windows_link.") }

    assert_match(/ferro_magnus_dylib\.dll/, File.binread(extension))
  end
end
