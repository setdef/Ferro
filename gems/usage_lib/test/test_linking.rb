# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"

# rustc links the extension with usage-lib and the crates only it uses
# compiled into it, and with the shared libraries of std, magnus, and each
# crate usage-lib shares with another gem, which their gems carry
# (gems/usage_lib/docs/contributors/design.md, "The crates").
class TestLinking < Minitest::Test
  include UsageSuite

  def test_the_gem_carries_no_shared_library
    libraries = Dir.children(NATIVE).grep(/\.(?:so|dylib|dll|bundle)\z/).grep_v(/\Aferro_usage_lib\./)

    assert_empty libraries
  end

  def test_the_extension_imports_the_libraries_of_std_and_magnus
    assert_match(/(?:lib)?std-\h+\.(?:so|dylib|dll)/, File.binread(extension))
    assert_match(/(?:lib)?ferro_magnus_dylib\.(?:so|dylib|dll)/, File.binread(extension))
  end

  # The libraries the extension records, by the crates usage-lib shares with
  # other gems. macOS's linker records each library the code refers to.
  # Linux's and Windows' record one only for a symbol the extension imports,
  # and the rest of these crates are macros, or generic or inline where
  # usage-lib calls them. A build has bitflags for its markdown, and, where
  # it is in the program, libc for its validation.
  RECORDED = if RbConfig::CONFIG["host_os"].include?("darwin")
    shared = %w[cfg_if either log memchr miette num_traits regex serde serde_core thiserror unicode_width winnow]
    shared += %w[bitflags] if U::FEATURES.include?("markdown")
    shared += %w[libc] if U::FEATURES.include?("validation")
    shared
  else
    %w[miette regex]
  end.freeze

  def test_the_extension_records_the_libraries_of_the_crates_usage_lib_shares
    recorded = File.binread(extension).scan(/(?:lib)?ferro_(\w+)_dylib\.(?:so|dylib|dll)/).flatten.uniq

    assert_empty RECORDED - recorded
  end

  private def extension
    $LOADED_FEATURES.find { |path| File.basename(path).start_with?("ferro_usage_lib.") }
  end
end
