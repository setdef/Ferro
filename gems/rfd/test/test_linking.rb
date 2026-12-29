# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"

# rustc links the extension with the shared library of each crate that
# another Ferro gem holds, rather than with a copy of the crate inside the
# extension (gems/rfd/docs/contributors/design.md, "The crates it shares").
class TestLinking < Minitest::Test
  include RfdSuite

  # On Linux the extension's own name ends in .so, so it is left out by name.
  def test_the_gem_carries_no_shared_library
    carried = Dir.children(File.dirname(extension)).grep(/\.(?:so|dylib|dll)\z/).grep_v(/\Aferro_rfd\./)

    assert_empty carried
  end

  # magnus holds code that every build calls, as raw-window-handle's library
  # holds the conversions of the handles a parent answers, so every system's
  # linker records their libraries, and std's.
  def test_the_extension_imports_the_libraries_of_std_magnus_and_raw_window_handle
    binary = File.binread(extension)

    assert_match(/(?:lib)?std-\h+\.(?:so|dylib|dll)/, binary)
    assert_match(/(?:lib)?ferro_magnus_dylib\.(?:so|dylib|dll)/, binary)
    assert_match(/(?:lib)?ferro_raw_window_handle_dylib\.(?:so|dylib|dll)/, binary)
  end

  # A build for the desktop portal calls code that log's and
  # percent-encoding's libraries hold, and on Linux ferro-std's toolchain
  # links the extension with LLD, which records them, where GNU ld left them
  # out (gems/std/docs/contributors/design.md, "The linker on Linux"). The
  # GTK backends import nothing from either.
  if RfdSuite::PORTAL
    def test_the_extension_records_the_libraries_of_log_and_percent_encoding
      recorded = File.binread(extension).scan(/libferro_(\w+)_dylib\.so/).flatten

      assert_empty %w[log percent_encoding] - recorded
    end
  end

  private def extension
    $LOADED_FEATURES.find { |path| File.basename(path).start_with?("ferro_rfd.") }
  end
end
