# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"
require_relative "../ext/ferro_runtime/toolchain"

# What extconf.rb refuses to build with, given each machine's toolchain as
# values: every Ferro gem builds with one rustc, and ferro-runtime on
# Windows x64 for Rust's gnullvm target, with llvm-mingw's clang
# (docs/contributors/adr/007.md, items 3 and 6).
class TestToolchain < Minitest::Test
  include RuntimeSuite

  PINNED = "rustc #{FerroRuntimeToolchain::RUST} (20ddd0171 2026-11-25)".freeze

  private def toolchain(rustc_version: PINNED, windows_x64: false, clang: false, target_libdir: "/rust/lib")
    FerroRuntimeToolchain.new(rustc_version:, windows_x64:, clang:, target_libdir:)
  end

  def test_the_pinned_rustc_builds_on_linux_and_macos
    assert_nil toolchain.check!
    assert_nil toolchain.target
  end

  def test_another_rustc_is_refused_with_both_versions
    error = assert_raises(FerroRuntimeToolchain::Refused) { toolchain(rustc_version: "rustc 1.99.1 (abc 2026-10-01)").check! }

    assert_includes error.message, "rustc #{FerroRuntimeToolchain::RUST}"
    assert_includes error.message, "rustc 1.99.1"
  end

  # A gem that links the runtime's library builds with the rustc that built
  # it, commit and all, which Ferro::Runtime::RUSTC names.
  def test_a_dependent_is_refused_another_build_of_the_pinned_release
    other = "rustc #{FerroRuntimeToolchain::RUST} (0123456789 2026-11-26)"
    error = assert_raises(FerroRuntimeToolchain::Refused) { toolchain(rustc_version: other).check!(PINNED) }

    assert_includes error.message, PINNED
    assert_includes error.message, other
    assert_nil toolchain.check!(PINNED)
  end

  def test_no_rustc_is_refused
    assert_raises(FerroRuntimeToolchain::Refused) { toolchain(rustc_version: nil).check! }
  end

  def test_windows_x64_builds_for_gnullvm_with_llvm_mingws_clang
    built = toolchain(windows_x64: true, clang: true)

    assert_nil built.check!
    assert_equal "x86_64-pc-windows-gnullvm", built.target
  end

  def test_windows_x64_without_llvm_mingw_is_refused_naming_it
    error = assert_raises(FerroRuntimeToolchain::Refused) { toolchain(windows_x64: true).check! }

    assert_includes error.message, "llvm-mingw #{FerroRuntimeToolchain::LLVM_MINGW}"
    assert_includes error.message, "x86_64-w64-mingw32-clang"
  end

  def test_windows_x64_without_the_gnullvm_standard_library_is_refused
    error = assert_raises(FerroRuntimeToolchain::Refused) do
      toolchain(windows_x64: true, clang: true, target_libdir: nil).check!
    end

    assert_includes error.message, "rustup target add x86_64-pc-windows-gnullvm"
  end

  def test_a_windows_x64_ruby_is_told_by_its_platform
    assert FerroRuntimeToolchain.windows_x64?("x64-mingw-ucrt")
    refute FerroRuntimeToolchain.windows_x64?("aarch64-mingw-ucrt")
    refute FerroRuntimeToolchain.windows_x64?("x86_64-linux")
    refute FerroRuntimeToolchain.windows_x64?("arm64-darwin25")
  end

  def test_this_machine_is_asked_for_its_toolchain
    machine = FerroRuntimeToolchain.of(windows_x64: false, path: "")

    assert_nil machine.check!
    assert File.directory?(machine.target_libdir)
  end

  def test_a_clang_on_path_counts
    Dir.mktmpdir("ferro-clang") do |dir|
      File.write(File.join(dir, "x86_64-w64-mingw32-clang"), "")
      machine = FerroRuntimeToolchain.of(rustc: "rustc-that-is-missing", windows_x64: false, path: dir)

      assert_raises(FerroRuntimeToolchain::Refused) { machine.check! }
      assert_nil machine.target_libdir
    end
  end
end
