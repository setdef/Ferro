# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# What extconf.rb builds with and refuses to build with, given each
# machine's toolchain as values: every Ferro gem builds with one rustc,
# whose shared library of std the gem carries, and on Windows x64 for
# Rust's gnullvm target, with llvm-mingw's clang
# (gems/std/docs/contributors/design.md).
class TestToolchain < Minitest::Test
  include StdSuite

  PINNED = "rustc #{FerroStdToolchain::RUST} (20ddd0171 2026-11-25)".freeze

  # A folder of a target's standard library, holding +files+, for the
  # length of the block.
  private def target_libdir(*files)
    Dir.mktmpdir("ferro-std-libdir") do |dir|
      files.each { |file| File.write(File.join(dir, file), "") }
      yield dir
    end
  end

  private def toolchain(target_libdir, rustc_version: PINNED, windows_x64: false, clang: false)
    FerroStdToolchain.new(rustc_version:, windows_x64:, clang:, target_libdir:)
  end

  def test_the_pinned_rustc_builds_for_its_host_on_linux_and_macos
    target_libdir("libstd-0123abcd.rlib", "libstd-0123abcd.so") do |dir|
      built = toolchain(dir)

      assert_nil built.check!
      assert_nil built.target
      assert_equal File.join(dir, "libstd-0123abcd.so"), built.std
    end
  end

  def test_rustc_links_std_as_a_shared_library
    assert_equal %w[-C prefer-dynamic], toolchain(nil).rustc_args
  end

  def test_another_rustc_is_refused_with_both_versions
    target_libdir("libstd-0123abcd.dylib") do |dir|
      error = assert_raises(FerroStdToolchain::Refused) { toolchain(dir, rustc_version: "rustc 1.99.1 (abc 2026-10-01)").check! }

      assert_includes error.message, "rustc #{FerroStdToolchain::RUST}"
      assert_includes error.message, "rustc 1.99.1"
    end
  end

  def test_no_rustc_is_refused
    assert_raises(FerroStdToolchain::Refused) { toolchain(nil, rustc_version: nil).check! }
  end

  def test_a_target_without_a_shared_library_of_std_is_refused
    target_libdir("libstd-0123abcd.rlib") do |dir|
      error = assert_raises(FerroStdToolchain::Refused) { toolchain(dir).check! }

      assert_includes error.message, dir
      assert_nil toolchain(dir).std
    end
  end

  def test_windows_x64_builds_for_gnullvm_linked_by_llvm_mingws_clang
    target_libdir("std-0123abcd.dll", "std-0123abcd.dll.lib") do |dir|
      built = toolchain(dir, windows_x64: true, clang: true)

      assert_nil built.check!
      assert_equal "x86_64-pc-windows-gnullvm", built.target
      assert_equal File.join(dir, "std-0123abcd.dll"), built.std
      assert_equal %w[-C prefer-dynamic -C linker=x86_64-w64-mingw32-clang], built.rustc_args
    end
  end

  def test_windows_x64_without_llvm_mingw_is_refused_naming_it
    target_libdir("std-0123abcd.dll") do |dir|
      error = assert_raises(FerroStdToolchain::Refused) { toolchain(dir, windows_x64: true).check! }

      assert_includes error.message, "llvm-mingw #{FerroStdToolchain::LLVM_MINGW}"
      assert_includes error.message, "x86_64-w64-mingw32-clang"
    end
  end

  def test_windows_x64_without_the_gnullvm_standard_library_is_refused
    error = assert_raises(FerroStdToolchain::Refused) { toolchain(nil, windows_x64: true, clang: true).check! }

    assert_includes error.message, "rustup target add x86_64-pc-windows-gnullvm"
  end

  def test_a_windows_x64_ruby_is_told_by_its_platform
    assert FerroStdToolchain.windows_x64?("x64-mingw-ucrt")
    refute FerroStdToolchain.windows_x64?("aarch64-mingw-ucrt")
    refute FerroStdToolchain.windows_x64?("x86_64-linux")
    refute FerroStdToolchain.windows_x64?("arm64-darwin25")
  end

  def test_this_machine_is_asked_for_its_toolchain
    machine = FerroStdToolchain.of(windows_x64: false, path: "")

    assert_nil machine.check!
    assert_match FerroStdToolchain::STD, File.basename(machine.std)
  end

  def test_a_machine_without_rustc_has_no_std_and_is_refused
    Dir.mktmpdir("ferro-clang") do |dir|
      File.write(File.join(dir, "x86_64-w64-mingw32-clang"), "")
      machine = FerroStdToolchain.of(rustc: "rustc-that-is-missing", windows_x64: false, path: dir)

      assert_raises(FerroStdToolchain::Refused) { machine.check! }
      assert_nil machine.std
    end
  end
end
