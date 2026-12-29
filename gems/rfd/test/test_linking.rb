# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"
require "fileutils"

# rustc links the extension with rfd's shared library, which the gem carries
# beside it, rather than with a copy of rfd inside the extension, and with the
# shared libraries of the gems it requires. rfd's library takes each crate it
# shares with another gem from the library of that crate's gem, and the gem
# carries none of those (gems/rfd/docs/contributors/design.md, "The crates it
# shares").
class TestLinking < Minitest::Test
  include RfdSuite

  # A copy of the gem's lib folder in +into+, without rfd's shared library
  # beside the extension where +without_dylib+.
  private def lib_copy(into, without_dylib:)
    FileUtils.cp_r(File.join(ROOT, "lib"), into)
    FileUtils.rm(File.join(into, "lib", "ferro", "rfd", RfdSuite.dylib)) if without_dylib
    File.join(into, "lib")
  end

  # Loads the gem in a child Ruby from +lib+, and the gems it needs from
  # where they are.
  private def loads_from(lib)
    includes = [lib, *LIBS.drop(1)].flat_map { |each| ["-I", each] }
    Open3.capture3(UNBUNDLED.merge("PATH" => RfdSuite.path_without_native), RbConfig.ruby, *includes, "-",
      stdin_data: %(require "ferro/rfd"; print Ferro::Rfd::VERSION))
  end

  def test_the_gem_loads_with_rfd_beside_the_extension
    Dir.mktmpdir("ferro-rfd") do |dir|
      printed, errors, status = loads_from(lib_copy(dir, without_dylib: false))

      assert_predicate status, :success?, errors
      assert_equal Ferro::Rfd::VERSION, printed
    end
  end

  def test_the_extension_needs_rfd_beside_it
    Dir.mktmpdir("ferro-rfd") do |dir|
      _, errors, status = loads_from(lib_copy(dir, without_dylib: true))

      refute_predicate status, :success?
      assert_match(/LoadError/, errors)
    end
  end

  # ferro-raw_window_handle's library, under the name of rfd's, exports none
  # of the names the extension was built to import, as a library built with
  # another release or other features lacks some. Ruby raises as it loads the
  # extension, on every system, rather than ending at the first call.
  def test_the_extension_beside_a_library_it_was_not_built_against_raises_load_error
    other = RfdSuite.dylib.sub("ferro_rfd", "ferro_raw_window_handle")
    Dir.mktmpdir("ferro-rfd") do |dir|
      lib = lib_copy(dir, without_dylib: true)
      FileUtils.cp(File.join(RfdSuite.lib_of("ferro/raw_window_handle"), "ferro", "raw_window_handle", other),
        File.join(lib, "ferro", "rfd", RfdSuite.dylib))
      _, errors, status = loads_from(lib)

      refute_predicate status, :success?
      assert_match(/LoadError/, errors)
    end
  end

  # On Linux the extension's own name ends in .so, so it is left out by name.
  def test_the_gem_carries_no_library_but_rfds
    carried = Dir.children(NATIVE).grep(/\.(?:so|dylib|dll)\z/).grep_v(/\Aferro_rfd\./)

    assert_equal [RfdSuite.dylib], carried
  end

  # magnus holds code that every build calls, as raw-window-handle's library
  # holds the conversions of the handles a parent answers, so every system's
  # linker records their libraries, and std's.
  def test_rfds_library_imports_the_libraries_of_std_magnus_and_raw_window_handle
    binary = File.binread(File.join(NATIVE, RfdSuite.dylib))

    assert_match(/(?:lib)?std-\h+\.(?:so|dylib|dll)/, binary)
    assert_empty %w[magnus raw_window_handle] - recorded(binary)
  end

  def test_the_extension_imports_rfds_library_and_magnuss
    assert_empty %w[rfd magnus] - recorded(File.binread(extension))
  end

  # A build for the desktop portal calls code that log's and
  # percent-encoding's libraries hold, and on Linux rfd's library links with
  # LLD, which records them, where GNU ld left them out
  # (gems/std/docs/contributors/design.md, "The linker on Linux"). The GTK
  # backends import nothing from either.
  if RfdSuite::PORTAL
    def test_rfds_library_records_the_libraries_of_log_and_percent_encoding
      assert_empty %w[log percent_encoding] - recorded(File.binread(File.join(NATIVE, RfdSuite.dylib)))
    end
  end

  # The Ferro gems' libraries that +binary+ records, by crate.
  private def recorded(binary)
    binary.scan(/(?:lib)?ferro_(\w+)_dylib\.(?:so|dylib|dll)/).flatten.uniq
  end

  private def extension
    $LOADED_FEATURES.find { |path| File.basename(path).start_with?("ferro_rfd.") }
  end
end
