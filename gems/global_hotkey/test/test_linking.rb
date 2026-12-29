# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0 OR MIT
#++

require "test_helper"
require "fileutils"
require "tmpdir"

# rustc links the extension with global-hotkey's shared library, which the
# gem carries beside it, rather than with a copy of global-hotkey inside the
# extension, and with the shared libraries of magnus, bytes, rb-sys, and std
# that ferro-magnus, ferro-bytes, ferro-rb_sys, and ferro-std carry
# (gems/global_hotkey/docs/contributors/design.md, "The crates").
class TestLinking < Minitest::Test
  include HotkeySuite

  # A copy of the gem's lib folder in +into+, without global-hotkey's shared
  # library beside the extension where +without_dylib+.
  private def lib_copy(into, without_dylib:)
    FileUtils.cp_r(File.join(ROOT, "lib"), into)
    FileUtils.rm(File.join(into, "lib", "ferro", "global_hotkey", HotkeySuite.dylib)) if without_dylib
    File.join(into, "lib")
  end

  # Loads the gem in a child Ruby from +lib+, and the gems it needs from
  # where they are.
  private def loads_from(lib)
    includes = [lib, *LIBS.drop(1)].flat_map { |each| ["-I", each] }
    Open3.capture3(UNBUNDLED.merge("PATH" => HotkeySuite.path_without_native), RbConfig.ruby, *includes, "-",
      stdin_data: %(require "ferro/global_hotkey"; print Ferro::GlobalHotkey::VERSION))
  end

  def test_the_gem_loads_with_global_hotkey_beside_the_extension
    Dir.mktmpdir("ferro-global_hotkey") do |dir|
      printed, errors, status = loads_from(lib_copy(dir, without_dylib: false))

      assert_predicate status, :success?, errors
      assert_equal GlobalHotkey::VERSION, printed
    end
  end

  def test_the_extension_needs_global_hotkey_beside_it
    Dir.mktmpdir("ferro-global_hotkey") do |dir|
      _, errors, status = loads_from(lib_copy(dir, without_dylib: true))

      refute_predicate status, :success?
      assert_match(/LoadError/, errors)
    end
  end

  # On Linux the extension's own name ends in .so, so it is left out by name.
  def test_the_gem_carries_no_library_but_global_hotkeys
    carried = Dir.children(NATIVE).grep(/\.(?:so|dylib|dll)\z/).grep_v(/\Aferro_global_hotkey\./)

    assert_equal [HotkeySuite.dylib], carried
  end

  def test_the_extension_imports_the_libraries_of_std_and_magnus
    assert_match(/(?:lib)?std-\h+\.(?:so|dylib|dll)/, File.binread(extension))
    assert_match(/(?:lib)?ferro_magnus_dylib\.(?:so|dylib|dll)/, File.binread(extension))
  end

  private def extension
    $LOADED_FEATURES.find { |path| File.basename(path).start_with?("ferro_global_hotkey.") }
  end
end
