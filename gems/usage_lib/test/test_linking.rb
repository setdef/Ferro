# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"
require "fileutils"
require "tmpdir"

# rustc links the extension with usage-lib's shared library, which the gem
# carries beside it, rather than with a copy of usage-lib inside the extension.
# usage-lib's library takes each crate usage-lib shares with another gem from
# the library of that crate's gem, and the gem carries none of those
# (gems/usage_lib/docs/contributors/design.md, "The crates").
class TestLinking < Minitest::Test
  include UsageSuite

  # A copy of the gem's lib folder in +into+, as the block leaves its folder
  # of the extension, and that lib folder.
  private def lib_copy(into)
    FileUtils.cp_r(File.join(ROOT, "lib"), into)
    yield File.join(into, "lib", "ferro", "usage_lib") if block_given?
    File.join(into, "lib")
  end

  # Loads the gem in a child Ruby from +lib+, and the gems it needs from
  # where they are.
  private def loads_from(lib)
    includes = [lib, *LIBS.drop(1)].flat_map { |each| ["-I", each] }
    Open3.capture3(UNBUNDLED.merge("PATH" => UsageSuite.path_without_native), RbConfig.ruby, *includes, "-",
      stdin_data: %(require "ferro/usage_lib"; print Ferro::UsageLib::Spec.from_str("bin x").bin))
  end

  def test_the_gem_loads_with_usage_lib_beside_the_extension
    Dir.mktmpdir("ferro-usage_lib") do |dir|
      printed, errors, status = loads_from(lib_copy(dir))

      assert_predicate status, :success?, errors
      assert_equal "x", printed
    end
  end

  def test_the_extension_needs_usage_lib_beside_it
    Dir.mktmpdir("ferro-usage_lib") do |dir|
      _, errors, status = loads_from(lib_copy(dir) { |folder| FileUtils.rm(File.join(folder, UsageSuite.dylib)) })

      refute_predicate status, :success?
      assert_match(/LoadError/, errors)
    end
  end

  # miette's library, under the name of usage-lib's, exports none of the names the
  # extension was built to import, as a library built with another release or
  # other features lacks some. Ruby raises as it loads the extension, on
  # every system, rather than ending at the first call.
  def test_the_extension_beside_a_library_it_was_not_built_against_raises_load_error
    miette = File.join(UsageSuite.lib_of("ferro/miette"), "ferro", "miette", UsageSuite.dylib.sub("ferro_usage_lib", "ferro_miette"))
    Dir.mktmpdir("ferro-usage_lib") do |dir|
      _, errors, status = loads_from(lib_copy(dir) { |folder| FileUtils.cp(miette, File.join(folder, UsageSuite.dylib)) })

      refute_predicate status, :success?
      assert_match(/LoadError/, errors)
    end
  end

  # On Linux the extension's own name ends in .so, so it is left out by name.
  def test_the_gem_carries_no_library_but_usage_libs
    carried = Dir.children(NATIVE).grep(/\.(?:so|dylib|dll)\z/).grep_v(/\Aferro_usage_lib\./)

    assert_equal [UsageSuite.dylib], carried
  end

  def test_the_extension_records_the_libraries_of_usage_lib_and_magnus
    assert_empty %w[usage_lib magnus] - recorded(extension)
  end

  # The libraries that usage-lib's library records, by the crates usage-lib
  # shares with other gems. macOS's linker records each library the code refers
  # to. Linux's and Windows' record one only for a symbol imported from it, and
  # the rest of these crates are macros, or generic or inline where usage-lib
  # calls them. A build has bitflags for its markdown, and libc for its
  # validation.
  RECORDED = if RbConfig::CONFIG["host_os"].include?("darwin")
    shared = %w[cfg_if either log memchr miette num_traits regex serde serde_core thiserror unicode_width winnow]
    shared += %w[bitflags] if U::FEATURES.include?("markdown")
    shared += %w[libc] if U::FEATURES.include?("validation")
    shared
  else
    %w[miette regex]
  end.freeze

  def test_usage_lib_s_library_takes_the_crates_usage_lib_shares_from_their_libraries
    assert_empty RECORDED - recorded(File.join(NATIVE, UsageSuite.dylib))
  end

  private def extension
    $LOADED_FEATURES.find { |path| File.basename(path).start_with?("ferro_usage_lib.") && !path.end_with?(".rb") }
  end

  # The Ferro gems' libraries that +file+ records, by crate.
  private def recorded(file)
    File.binread(file).scan(/(?:lib)?ferro_(\w+)_dylib\.(?:so|dylib|dll)/).flatten.uniq
  end
end
