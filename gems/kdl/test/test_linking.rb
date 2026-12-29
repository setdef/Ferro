# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0
#++

require "test_helper"
require "fileutils"
require "tmpdir"

# rustc links the extension with kdl's shared library, which the gem carries
# beside it, rather than with a copy of kdl inside the extension. kdl's
# library takes each crate kdl shares with another gem from the library of
# that crate's gem, and the gem carries none of those
# (gems/kdl/docs/contributors/design.md, "The crates").
class TestLinking < Minitest::Test
  include KdlSuite

  # A copy of the gem's lib folder in +into+, as the block leaves its folder
  # of the extension, and that lib folder.
  private def lib_copy(into)
    FileUtils.cp_r(File.join(ROOT, "lib"), into)
    yield File.join(into, "lib", "ferro", "kdl") if block_given?
    File.join(into, "lib")
  end

  # Loads the gem in a child Ruby from +lib+, and the gems it needs from
  # where they are.
  private def loads_from(lib)
    includes = [lib, *LIBS.drop(1)].flat_map { |each| ["-I", each] }
    Open3.capture3(UNBUNDLED.merge("PATH" => KdlSuite.path_without_native), RbConfig.ruby, *includes, "-",
      stdin_data: %(require "ferro/kdl"; print Ferro::Kdl::KdlDocument.parse("a 1").to_s))
  end

  def test_the_gem_loads_with_kdl_beside_the_extension
    Dir.mktmpdir("ferro-kdl") do |dir|
      printed, errors, status = loads_from(lib_copy(dir))

      assert_predicate status, :success?, errors
      assert_equal "a 1", printed
    end
  end

  def test_the_extension_needs_kdl_beside_it
    Dir.mktmpdir("ferro-kdl") do |dir|
      _, errors, status = loads_from(lib_copy(dir) { |folder| FileUtils.rm(File.join(folder, KdlSuite.dylib)) })

      refute_predicate status, :success?
      assert_match(/LoadError/, errors)
    end
  end

  # miette's library, under the name of kdl's, exports none of the names the
  # extension was built to import, as a library built with another release or
  # other features lacks some. Ruby raises as it loads the extension, on
  # every system, rather than ending at the first call.
  def test_the_extension_beside_a_library_it_was_not_built_against_raises_load_error
    miette = File.join(KdlSuite.lib_of("ferro/miette"), "ferro", "miette", KdlSuite.dylib.sub("ferro_kdl", "ferro_miette"))
    Dir.mktmpdir("ferro-kdl") do |dir|
      _, errors, status = loads_from(lib_copy(dir) { |folder| FileUtils.cp(miette, File.join(folder, KdlSuite.dylib)) })

      refute_predicate status, :success?
      assert_match(/LoadError/, errors)
    end
  end

  # On Linux the extension's own name ends in .so, so it is left out by name.
  def test_the_gem_carries_no_library_but_kdls
    carried = Dir.children(NATIVE).grep(/\.(?:so|dylib|dll)\z/).grep_v(/\Aferro_kdl\./)

    assert_equal [KdlSuite.dylib], carried
  end

  def test_the_extension_records_the_libraries_of_kdl_and_magnus
    assert_empty %w[kdl magnus] - recorded(extension)
  end

  # The libraries that the extension and kdl's library record between them,
  # by the crates kdl shares with other gems. macOS's linker records each
  # library the code refers to. Linux's and Windows' record one only for a
  # symbol imported from it, and the rest of these crates are macros, or
  # generic or inline where kdl and the extension call them.
  V1 = Kdl::FEATURES.include?("v1") ? %w[memchr once_cell] : []

  RECORDED = if RbConfig::CONFIG["host_os"].include?("darwin")
    %w[cfg_if miette num_traits serde serde_core unicode_width] + V1
  else
    %w[miette serde_core]
  end.freeze

  def test_the_gem_takes_the_crates_kdl_shares_from_their_libraries
    assert_empty RECORDED - (recorded(extension) | recorded(File.join(NATIVE, KdlSuite.dylib)))
  end

  private def extension
    $LOADED_FEATURES.find { |path| File.basename(path).start_with?("ferro_kdl.") && !path.end_with?(".rb") }
  end

  # The Ferro gems' libraries that +file+ records, by crate.
  private def recorded(file)
    File.binread(file).scan(/(?:lib)?ferro_(\w+)_dylib\.(?:so|dylib|dll)/).flatten.uniq
  end
end
