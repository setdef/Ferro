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

  # The extension the suite loaded.
  private def extension
    $LOADED_FEATURES.find { |path| File.basename(path).start_with?("ferro_tao.") && !path.end_with?(".rb") }
  end

  # The libraries that the extension records, by crate. macOS's linker
  # records each one the code refers to. Those of Linux and Windows record one
  # only for a symbol the extension imports from it, so for a crate that the
  # extension reaches through macros and generic code alone they record none.
  # log's and magnus's hold statics that the extension reads, log's the one
  # logger of the process.
  RECORDED = if RbConfig::CONFIG["host_os"].include?("darwin")
    %w[
      bitflags
      block2
      core_foundation_sys
      crossbeam_channel
      dispatch2
      dpi
      libc
      log
      magnus
      objc2
      objc2_app_kit
      objc2_core_foundation
      objc2_foundation
      raw_window_handle
      rb_sys
      smallvec
      url
]
  else
    %w[log magnus]
  end.freeze

  def test_the_extension_records_the_libraries_of_the_crates_tao_shares
    assert_empty RECORDED - File.binread(extension).scan(/(?:lib)?ferro_(\w+)_dylib\.(?:so|dylib|dll)/).flatten.uniq
  end

  # On Linux the extension's own name ends in .so, so it is left out by name.
  def test_the_gem_carries_no_library
    assert_empty Dir.children(File.dirname(extension)).grep(/\.(?:so|dylib|dll)\z/).grep_v(/\Aferro_tao\./)
  end
end
