# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0
#++

require "test_helper"

# rustc links the extension with global-hotkey and the crates below it
# compiled into it, and with the shared libraries of magnus, bytes, rb-sys,
# and std that ferro-magnus, ferro-bytes, ferro-rb_sys, and ferro-std carry
# (gems/global_hotkey/docs/contributors/design.md, "The crates").
class TestLinking < Minitest::Test
  include HotkeySuite

  def test_the_extension_imports_the_libraries_of_std_and_magnus
    assert_match(/(?:lib)?std-\h+\.(?:so|dylib|dll)/, File.binread(extension))
    assert_match(/(?:lib)?ferro_magnus_dylib\.(?:so|dylib|dll)/, File.binread(extension))
  end

  private def extension
    $LOADED_FEATURES.find { |path| File.basename(path).start_with?("ferro_global_hotkey.") }
  end
end
