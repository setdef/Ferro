# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0
#++

require "test_helper"

# rustc links the extension with kdl and the crates only it uses compiled
# into it, and with the shared libraries of std, magnus, and each crate kdl
# shares with another gem, which their gems carry
# (gems/kdl/docs/contributors/design.md, "The crates").
class TestLinking < Minitest::Test
  include KdlSuite

  def test_the_gem_carries_no_shared_library
    libraries = Dir.children(NATIVE).grep(/\.(?:so|dylib|dll|bundle)\z/).grep_v(/\Aferro_kdl\./)

    assert_empty libraries
  end

  def test_the_extension_imports_the_libraries_of_std_and_magnus
    assert_match(/(?:lib)?std-\h+\.(?:so|dylib|dll)/, File.binread(extension))
    assert_match(/(?:lib)?ferro_magnus_dylib\.(?:so|dylib|dll)/, File.binread(extension))
  end

  # The libraries the extension records, by the crates kdl shares with other
  # gems. macOS's linker records each library the code refers to. Linux's and
  # Windows' record one only for a symbol the extension imports, and the rest
  # of these crates are macros, or generic or inline where kdl calls them.
  V1 = Kdl::FEATURES.include?("v1") ? %w[memchr once_cell] : []

  RECORDED = if RbConfig::CONFIG["host_os"].include?("darwin")
    %w[cfg_if miette num_traits serde serde_core unicode_width] + V1
  else
    %w[miette serde_core]
  end.freeze

  def test_the_extension_records_the_libraries_of_the_crates_kdl_shares
    recorded = File.binread(extension).scan(/(?:lib)?ferro_(\w+)_dylib\.(?:so|dylib|dll)/).flatten.uniq

    assert_empty RECORDED - recorded
  end

  private def extension
    $LOADED_FEATURES.find { |path| File.basename(path).start_with?("ferro_kdl.") }
  end
end
