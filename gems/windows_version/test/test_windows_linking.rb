# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

return unless RbConfig::CONFIG["host_os"].match?(/mingw|mswin/)

require "test_helper"

# rustc links the extension with windows-version's shared library, which the gem
# carries beside it, and with the shared libraries of magnus, bytes, rb-sys,
# and std that ferro-magnus, ferro-bytes, ferro-rb_sys, and ferro-std carry.
# The extension imports code from windows-version's library, so Windows loads it
# with the extension, from the folder the gem adds to the DLL search
# (gems/windows_version/docs/contributors/design.md, "Where the library is found").
class TestWindowsLinking < Minitest::Test
  include WindowsVersionSuite

  def test_the_build_puts_windows_version_beside_the_extension
    assert_includes Dir.children(NATIVE), DYLIB
  end

  # A copy of the gem's lib folder in +into+, without windows-version's shared
  # library beside the extension.
  private def lib_without_dylib(into)
    FileUtils.cp_r(File.join(ROOT, "lib"), into)
    FileUtils.rm(File.join(into, "lib", "ferro", "windows_version", DYLIB))
    File.join(into, "lib")
  end

  def test_the_extension_needs_the_library_beside_it
    Dir.mktmpdir("ferro-windows_version") do |dir|
      script = %(require "ferro/windows_version")
      _, errors, status = in_child(script, libs: [lib_without_dylib(dir), *LIBS.drop(1)],
        env: { "PATH" => WindowsVersionSuite.path_without_native })

      refute_predicate status, :success?
      assert_match(/LoadError/, errors)
    end
  end

  def test_loading_the_gem_adds_its_extension_s_folder_to_the_dll_search
    script = <<~RUBY
      require "ferro/windows_link"
      added = []
      record = Module.new { define_method(:add) { |folder| added << folder; super(folder) } }
      Ferro::Std.const_get(:DllFolders).prepend(record)
      require "ferro/windows_version"
      puts added.map { |folder| File.basename(folder) }
    RUBY

    printed, errors, status = in_child(script)

    assert_predicate status, :success?, errors
    assert_equal ["windows_version"], printed.lines(chomp: true)
  end

  def test_the_extension_imports_the_library_the_gem_carries
    extension = $LOADED_FEATURES.find { |path| File.basename(path).start_with?("ferro_windows_version.") }

    assert_includes File.binread(extension), DYLIB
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
  # (gems/windows_version/docs/contributors/design.md, "Reaching Ruby").
  def test_the_extension_imports_the_library_of_magnus_ferro_magnus_carries
    extension = $LOADED_FEATURES.find { |path| File.basename(path).start_with?("ferro_windows_version.") }

    assert_match(/ferro_magnus_dylib\.dll/, File.binread(extension))
  end
end
