# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# What extconf.rb builds with and refuses to build with, given each
# machine's toolchain as values: every Ferro gem builds with one rustc,
# whose shared library of std the gem carries, and on Windows x64 for
# Rust's gnullvm target, with llvm-mingw's clang, and on Linux with LLD
# where there is one (gems/std/docs/contributors/design.md).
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

  private def toolchain(target_libdir, rustc_version: PINNED, windows_x64: false, clang: false, **linking)
    FerroStdToolchain.new(rustc_version:, windows_x64:, clang:, target_libdir:, **linking)
  end

  # A toolchain's folder for one target, with its libraries' folder and,
  # where +gcc_ld+, its ld.lld, for the length of the block, which takes the
  # paths of the libraries' folder and ld.lld's.
  private def rustlib(gcc_ld:)
    Dir.mktmpdir("ferro-std-rustlib") do |dir|
      libdir = File.join(dir, "lib")
      folder = File.join(dir, "bin", "gcc-ld")
      FileUtils.mkdir_p([libdir, folder])
      File.write(File.join(folder, "ld.lld"), "") if gcc_ld
      yield libdir, folder
    end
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

  def test_every_crate_of_a_build_links_std_as_a_shared_library
    assert_equal %w[-C prefer-dynamic], toolchain(nil).rustflags
  end

  def test_on_linux_rustc_links_with_the_toolchains_lld
    rustlib(gcc_ld: true) do |libdir, folder|
      [false, true].each do |lld_on_path|
        assert_equal ["-C", "prefer-dynamic", "-C", "link-arg=-fuse-ld=lld", "-C", "link-arg=-B#{folder}"],
          toolchain(libdir, linux: true, lld_on_path:).rustc_args
      end
    end
  end

  def test_on_linux_a_toolchain_without_lld_links_with_the_one_on_path
    rustlib(gcc_ld: false) do |libdir, _|
      assert_equal %w[-C prefer-dynamic -C link-arg=-fuse-ld=lld], toolchain(libdir, linux: true, lld_on_path: true).rustc_args
    end
  end

  def test_on_linux_without_lld_rustc_keeps_its_linker
    rustlib(gcc_ld: false) do |libdir, _|
      assert_equal %w[-C prefer-dynamic], toolchain(libdir, linux: true).rustc_args
    end
  end

  def test_a_compiler_that_cannot_use_lld_keeps_its_linker
    rustlib(gcc_ld: true) do |libdir, folder|
      tried = nil
      cc_links = lambda do |flags|
        tried = flags
        false
      end

      assert_equal %w[-C prefer-dynamic], toolchain(libdir, linux: true, cc_links:).rustc_args
      assert_equal ["-fuse-ld=lld", "-B#{folder}"], tried
    end
  end

  def test_off_linux_rustc_keeps_its_linker
    rustlib(gcc_ld: true) do |libdir, _|
      assert_equal %w[-C prefer-dynamic], toolchain(libdir, lld_on_path: true).rustc_args
    end
  end

  # A musl Linux, as Alpine is, with what the build needs unless a keyword
  # takes it away.
  private def musl_toolchain(libdir, **machine)
    toolchain(libdir, linux: true, musl: true, lld_on_path: true, bindgen_clang: true, libclang: true, **machine)
  end

  def test_on_musl_every_crate_links_the_c_library_as_a_shared_one_too
    built = toolchain(nil, linux: true, musl: true)

    assert_equal ["-C", "target-feature=-crt-static", "--cfg", "ferro_system_lld"], built.target_flags
    assert_equal ["-C", "prefer-dynamic", *built.target_flags], built.rustflags
  end

  def test_off_musl_the_system_adds_no_flags
    [toolchain(nil), toolchain(nil, linux: true), toolchain(nil, windows_x64: true)].each do |built|
      assert_empty built.target_flags
    end
  end

  def test_on_musl_rustc_links_with_the_lld_on_path_and_not_the_toolchains
    rustlib(gcc_ld: true) do |libdir, _|
      assert_equal %w[-C prefer-dynamic -C link-arg=-fuse-ld=lld], musl_toolchain(libdir).rustc_args
    end
  end

  def test_on_musl_with_what_the_build_needs_the_check_passes
    target_libdir("libstd-0123abcd.so") do |dir|
      assert_nil musl_toolchain(dir).check!
    end
  end

  def test_on_musl_each_missing_tool_is_refused_with_the_packages_to_install
    target_libdir("libstd-0123abcd.so") do |dir|
      { lld_on_path: "ld.lld", bindgen_clang: "clang", libclang: "libclang" }.each do |keyword, tool|
        error = assert_raises(FerroStdToolchain::Refused) { musl_toolchain(dir, keyword => false).check! }

        assert_includes error.message, "lacks #{tool}."
        assert_includes error.message, "apk add build-base clang-dev lld rustup"
      end
    end
  end

  def test_on_musl_a_rustc_without_std_as_a_shared_library_is_told_to_use_rustups
    target_libdir("libstd-0123abcd.rlib") do |dir|
      error = assert_raises(FerroStdToolchain::Refused) { musl_toolchain(dir).check! }

      assert_includes error.message, "Alpine's rust package has none"
      assert_includes error.message, "apk add build-base clang-dev lld rustup"
    end
  end

  def test_a_musl_ruby_is_told_by_its_platform
    musl = FerroStdToolchain.of(rustc: "rustc-that-is-missing", windows_x64: false, path: "", host_os: "linux-musl")
    glibc = FerroStdToolchain.of(rustc: "rustc-that-is-missing", windows_x64: false, path: "", host_os: "linux")

    refute_empty musl.target_flags
    assert_empty glibc.target_flags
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
