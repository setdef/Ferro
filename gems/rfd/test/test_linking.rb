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

  # magnus holds code that every build calls, so every system's linker
  # records its library, and std's.
  def test_the_extension_imports_the_libraries_of_std_and_magnus
    binary = File.binread(extension)

    assert_match(/(?:lib)?std-\h+\.(?:so|dylib|dll)/, binary)
    assert_match(/(?:lib)?ferro_magnus_dylib\.(?:so|dylib|dll)/, binary)
  end

  private def extension
    $LOADED_FEATURES.find { |path| File.basename(path).start_with?("ferro_rfd.") }
  end
end
