# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# rustc links the extension with the shared libraries of the gems it
# requires, which those gems carry, rather than with a copy of each crate
# inside the extension (gems/notify_rust/docs/contributors/design.md, "The
# crates it shares").
class TestLinking < Minitest::Test
  include NotifySuite

  # rb-sys's library has something to import only for a Ruby newer than
  # 4.0, where rb-sys compiles C versions of Ruby's inline functions, which
  # an older Ruby has in Rust, inlined into the extension
  # (gems/rb_sys/docs/contributors/design.md, "rb-sys's C fallbacks").
  RB_SYS_FALLBACKS = (Gem::Version.new(RUBY_VERSION[/\A\d+\.\d+/]) > Gem::Version.new("4.0")) ? %w[rb_sys] : []

  # The libraries that Linux's extension imports from only where it is built
  # with zbus.
  ZBUS_LIBRARIES = ZBUS ? %w[crossbeam_utils proc_macro2 rustix serde_core] : []

  # The libraries the extension records, by crate, of those whose code it
  # calls. macOS's linker records each library the code refers to. Linux's
  # and Windows' record one only for a symbol imported from it, and the other
  # crates there are macros, or generic or inline where they are called.
  RECORDED = case RbConfig::CONFIG["host_os"]
  when /darwin/
    %w[
      bitflags
      block2
      bytes
      cfg_if
      core_foundation_sys
      dispatch2
      libc
      log
      magnus
      num_traits
      objc2
      objc2_core_foundation
      objc2_foundation
      rb_sys
      time
    ]
  when /mingw/
    %w[magnus windows windows_core] + RB_SYS_FALLBACKS
  else
    %w[image magnus] + ZBUS_LIBRARIES + RB_SYS_FALLBACKS
  end.freeze

  private def extension
    $LOADED_FEATURES.find { |path| File.basename(path).start_with?("ferro_notify_rust.") && !path.end_with?(".rb") }
  end

  # On Linux the extension's own name ends in .so, so it is left out by name.
  def test_the_gem_carries_no_library
    assert_empty Dir.children(File.dirname(extension)).grep(/\.(?:so|dylib|dll)\z/).grep_v(/\Aferro_notify_rust\./)
  end

  # The extension imports each library by its file name.
  def test_the_extension_records_the_libraries_of_the_crates_it_calls
    recorded = File.binread(extension).scan(/(?:lib)?ferro_(\w+)_dylib\.(?:so|dylib|dll)/).flatten.uniq

    assert_empty RECORDED - recorded
  end
end
