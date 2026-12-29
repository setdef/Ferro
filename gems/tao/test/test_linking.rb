# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0
#++

require "test_helper"

# rustc links the extension with the shared libraries of the gems it
# requires, which those gems carry, rather than with a copy of each crate
# inside the extension (gems/tao/docs/contributors/design.md, "The crates").
class TestLinking < Minitest::Test
  include TaoSuite

  # The folder of the extension the suite loaded.
  private def native
    File.dirname($LOADED_FEATURES.find { |path| File.basename(path).start_with?("ferro_tao.") && !path.end_with?(".rb") })
  end

  # On Linux the extension's own name ends in .so, so it is left out by name.
  def test_the_gem_carries_no_library
    assert_empty Dir.children(native).grep(/\.(?:so|dylib|dll)\z/).grep_v(/\Aferro_tao\./)
  end

  # The extension imports each library by its file name.
  def test_the_extension_reaches_ruby_through_ferro_magnuss_library
    extension = $LOADED_FEATURES.find { |path| File.basename(path).start_with?("ferro_tao.") && !path.end_with?(".rb") }

    assert_match(/(?:lib)?ferro_magnus_dylib\.(?:so|dylib|dll)/, File.binread(extension))
  end
end
