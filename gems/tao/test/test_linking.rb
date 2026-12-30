# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0
#++

require "test_helper"
require "fileutils"
require "tmpdir"

# rustc links the extension with tao's shared library, which the gem carries
# beside it, rather than with a copy of tao inside the extension, and with the
# shared libraries of the gems it requires. tao's library takes each crate it
# shares with another gem from the library of that crate's gem, and the gem
# carries none of those (gems/tao/docs/contributors/design.md, "The crates").
class TestLinking < Minitest::Test
  include TaoSuite

  # The extension the suite loaded.
  private def extension
    $LOADED_FEATURES.find { |path| File.basename(path).start_with?("ferro_tao.") && !path.end_with?(".rb") }
  end

  # The Ferro gems' libraries that +binary+ records, by crate.
  private def recorded(binary)
    File.binread(binary).scan(/(?:lib)?ferro_(\w+)_dylib\.(?:so|dylib|dll)/).flatten.uniq
  end

  # A copy of the gem's lib folder in +into+, without tao's shared library
  # beside the extension where +without_dylib+.
  private def lib_copy(into, without_dylib:)
    FileUtils.cp_r(File.join(ROOT, "lib"), into)
    FileUtils.rm(File.join(into, "lib", "ferro", "tao", TaoSuite.dylib)) if without_dylib
    File.join(into, "lib")
  end

  # Loads the gem in a child Ruby from +lib+, and the gems it needs from
  # where they are.
  private def loads_from(lib)
    includes = [lib, *LIBS.drop(1)].flat_map { |each| ["-I", each] }
    Open3.capture3(UNBUNDLED.merge("PATH" => TaoSuite.path_without_native), RbConfig.ruby, *includes, "-",
      stdin_data: %(require "ferro/tao"; print Ferro::Tao::VERSION))
  end

  def test_the_gem_loads_with_tao_beside_the_extension
    Dir.mktmpdir("ferro-tao") do |dir|
      printed, errors, status = loads_from(lib_copy(dir, without_dylib: false))

      assert_predicate status, :success?, errors
      assert_equal Ferro::Tao::VERSION, printed
    end
  end

  def test_the_extension_needs_tao_beside_it
    Dir.mktmpdir("ferro-tao") do |dir|
      _, errors, status = loads_from(lib_copy(dir, without_dylib: true))

      refute_predicate status, :success?
      assert_match(/LoadError/, errors)
    end
  end

  # ferro-dpi's library, under the name of tao's, exports none of the names
  # the extension was built to import, as a library built with another release
  # or other features lacks some. Ruby raises as it loads the extension, on
  # every system, rather than ending at the first call.
  def test_the_extension_beside_a_library_it_was_not_built_against_raises_load_error
    other = TaoSuite.dylib.sub("ferro_tao", "ferro_dpi")
    Dir.mktmpdir("ferro-tao") do |dir|
      lib = lib_copy(dir, without_dylib: true)
      FileUtils.cp(File.join(TaoSuite.lib_of("ferro/dpi"), "ferro", "dpi", other),
        File.join(lib, "ferro", "tao", TaoSuite.dylib))
      _, errors, status = loads_from(lib)

      refute_predicate status, :success?
      assert_match(/LoadError/, errors)
    end
  end

  # The libraries that tao's library records, by crate. macOS's linker
  # records each one the code refers to. Those of Linux and Windows record one
  # only for a symbol the library imports from it, so for a crate that the
  # library reaches through macros and generic code alone they record none.
  # log's and magnus's hold statics that the library reads, log's the one
  # logger of the process.
  RECORDED = if RbConfig::CONFIG["host_os"].include?("darwin")
    %w[
      bitflags
      block2
      core_foundation_sys
      crossbeam_channel
      dispatch2
      dpi
      libc
      log
      magnus
      objc2
      objc2_app_kit
      objc2_core_foundation
      objc2_foundation
      raw_window_handle
      smallvec
      url
]
  else
    %w[log magnus]
  end.freeze

  def test_taos_library_records_the_libraries_of_the_crates_tao_shares
    assert_empty RECORDED - recorded(File.join(NATIVE, TaoSuite.dylib))
  end

  def test_the_extension_records_taos_library_and_magnuss
    assert_empty %w[tao magnus] - recorded(extension)
  end

  # On Linux the extension's own name ends in .so, so it is left out by name.
  def test_the_gem_carries_no_library_but_taos
    carried = Dir.children(NATIVE).grep(/\.(?:so|dylib|dll)\z/).grep_v(/\Aferro_tao\./)

    assert_equal [TaoSuite.dylib], carried
  end
end
