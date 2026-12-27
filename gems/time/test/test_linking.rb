# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"
require "fileutils"
require "tmpdir"

# rustc links the extension with time's shared library, which the gem
# carries beside it, rather than with a copy of time inside the extension,
# and with the shared libraries of the gems it requires, which those gems
# carry (gems/time/docs/contributors/design.md, "The crates").
class TestLinking < Minitest::Test
  include TimeSuite

  # A copy of the gem's lib and ext folders in +into+, without time's shared
  # library beside the extension where +without_dylib+, and its lib folder.
  private def lib_copy(into, without_dylib:)
    FileUtils.cp_r(File.join(ROOT, "lib"), into)
    FileUtils.mkdir_p(File.join(into, "ext", "ferro_time"))
    FileUtils.cp(File.join(ROOT, "ext", "ferro_time", "features.rb"), File.join(into, "ext", "ferro_time"))
    FileUtils.rm(File.join(into, "lib", "ferro", "time", TimeSuite.dylib)) if without_dylib
    File.join(into, "lib")
  end

  # Loads the gem in a child Ruby from +lib+, and the gems it needs from
  # where they are.
  private def loads_from(lib)
    includes = [lib, *LIBS.drop(1)].flat_map { |each| ["-I", each] }
    Open3.capture3(UNBUNDLED.merge("PATH" => TimeSuite.path_without_native), RbConfig.ruby, *includes, "-",
      stdin_data: %(require "ferro/time"; print Ferro::Time::VERSION))
  end

  def test_the_gem_loads_with_time_beside_the_extension
    Dir.mktmpdir("ferro-time") do |dir|
      printed, errors, status = loads_from(lib_copy(dir, without_dylib: false))

      assert_predicate status, :success?, errors
      assert_equal Ferro::Time::VERSION, printed
    end
  end

  def test_the_extension_needs_time_beside_it
    Dir.mktmpdir("ferro-time") do |dir|
      _, errors, status = loads_from(lib_copy(dir, without_dylib: true))

      refute_predicate status, :success?
      assert_match(/LoadError/, errors)
    end
  end

  # The extension imports the shared libraries of magnus and of each crate
  # another gem holds by name, from the gems that carry them, and the gem
  # carries none of them. On Linux the extension's own name ends in .so, so
  # it is left out by name.
  def test_the_gem_carries_no_library_but_times
    carried = Dir.children(NATIVE).grep(/\.(?:so|dylib|dll)\z/).grep_v(/\Aferro_time\./)

    assert_equal [TimeSuite.dylib], carried
  end

  # The extension reaches Ruby through magnus, whose code it imports from
  # ferro-magnus's library, by that library's file name.
  def test_the_extension_imports_the_library_of_magnus_ferro_magnus_carries
    extension = $LOADED_FEATURES.find { |path| File.basename(path).start_with?("ferro_time.") && !path.end_with?(".rb") }

    assert_match(/(?:lib)?ferro_magnus_dylib\.(?:so|dylib|dll)/, File.binread(extension))
  end
end
