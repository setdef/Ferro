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

  def test_on_musl_every_crate_links_with_the_unwinder
    unwinder = Struct.new(:rustflags).new(%w[-l dylib=ferro_unwinder])
    built = toolchain(nil, linux: true, musl: true, unwinder:)

    assert_equal ["-C", "target-feature=-crt-static", "-l", "dylib=ferro_unwinder", "--cfg", "ferro_system_lld"], built.target_flags
    assert_same unwinder, built.unwinder
  end

  def test_this_machine_links_with_the_unwinder_for_musl_alone
    asked = []
    unwinders = Struct.new(:asked) { def of(*given) = asked << given }.new(asked)
    given = { rustc: "rustc-that-is-missing", windows_x64: false, path: "", cc: "musl-cc", given_target: nil, unwinders: }

    assert_nil FerroStdToolchain.of(host_os: "linux", **given).unwinder
    assert_empty asked
    refute_nil FerroStdToolchain.of(host_os: "linux-musl", **given).unwinder
    assert_equal [[nil, "musl-cc"]], asked
  end

  def test_the_notices_for_std_are_those_the_toolchain_has
    Dir.mktmpdir("ferro-std-sysroot") do |sysroot|
      libdir = File.join(sysroot, "lib", "rustlib", MUSL, "lib")
      doc = File.join(sysroot, "share", "doc", "rust")
      FileUtils.mkdir_p([libdir, File.join(doc, "licenses")])
      found = ["COPYRIGHT-library.html", "licenses/Unicode-3.0.txt"].map { |name| File.join(doc, name) }
      found.each { |file| File.write(file, "") }

      assert_equal found, toolchain(libdir).notices
      assert_empty toolchain(nil).notices
    end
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

  MUSL = "x86_64-unknown-linux-musl"
  GLIBC = "x86_64-unknown-linux-gnu"

  # A build on a glibc Linux for another target, which Cargo or rb_sys was
  # given, whose C compiler says it compiles for +cc_machine+.
  private def cross_toolchain(libdir, given_target: MUSL, cc_machine: "x86_64-linux-musl", **machine)
    toolchain(libdir, given_target:, host: GLIBC, linux: true, musl: given_target.include?("musl"),
      cc: "cross-cc", cc_machine: -> { cc_machine }, **machine)
  end

  def test_cargo_builds_for_the_target_it_was_given
    assert_equal MUSL, cross_toolchain(nil).target
    assert_equal GLIBC, toolchain(nil, given_target: GLIBC, host: GLIBC).target
  end

  def test_windows_x64_builds_for_gnullvm_where_the_target_given_is_a_windows_one
    ["x86_64-pc-windows-gnu", "x86_64-pc-windows-gnullvm"].each do |given_target|
      assert_equal "x86_64-pc-windows-gnullvm", toolchain(nil, windows_x64: true, given_target:).target
    end
    assert_equal MUSL, toolchain(nil, windows_x64: true, given_target: MUSL).target
  end

  def test_a_target_given_without_a_shared_library_of_std_is_refused_naming_it
    target_libdir("libstd-0123abcd.rlib") do |dir|
      [nil, dir].each do |libdir|
        error = assert_raises(FerroStdToolchain::Refused) { cross_toolchain(libdir).check! }

        assert_includes error.message, "rustup target add #{MUSL} --toolchain #{FerroStdToolchain::RUST}"
      end
    end
  end

  def test_a_c_compiler_for_the_target_passes
    target_libdir("libstd-0123abcd.so") do |dir|
      assert_nil cross_toolchain(dir).check!
      assert_nil cross_toolchain(dir, cc_machine: "x86_64-alpine-linux-musl").check!
      assert_nil cross_toolchain(dir, given_target: "aarch64-unknown-linux-gnu", cc_machine: "aarch64-linux-gnu").check!
      assert_nil cross_toolchain(dir, given_target: "armv7-unknown-linux-gnueabihf", cc_machine: "arm-linux-gnueabihf").check!
    end
  end

  def test_a_c_compiler_for_another_target_is_refused_naming_both
    target_libdir("libstd-0123abcd.so") do |dir|
      ["x86_64-linux-gnu", "x86_64-redhat-linux", "aarch64-linux-musl", "x86_64-w64-mingw32", nil].each do |cc_machine|
        error = assert_raises(FerroStdToolchain::Refused) { cross_toolchain(dir, cc_machine:).check! }

        assert_includes error.message, "compile for #{MUSL}"
        assert_includes error.message, "cross-cc"
        assert_includes error.message, cc_machine.to_s
        assert_includes error.message, "Install a C compiler for #{MUSL}"
      end
    end
  end

  def test_off_linux_the_c_compiler_is_not_asked_what_it_compiles_for
    target_libdir("libstd-0123abcd.dylib") do |dir|
      built = toolchain(dir, given_target: "x86_64-apple-darwin", host: "aarch64-apple-darwin", cc_machine: -> { flunk })

      assert_nil built.check!
    end
  end

  def test_a_target_given_that_is_the_host_is_built_as_one_not_given
    target_libdir("libstd-0123abcd.so") do |dir|
      built = toolchain(dir, given_target: MUSL, host: MUSL, linux: true, musl: true, cc_machine: -> { flunk })

      assert_includes built.target_flags, "ferro_system_lld"
      assert_raises(FerroStdToolchain::Refused) { built.check! }
    end
  end

  def test_for_musl_from_another_system_every_crate_links_the_c_library_as_a_shared_one
    assert_equal %w[-C target-feature=-crt-static], cross_toolchain(nil).target_flags
    assert_empty cross_toolchain(nil, given_target: "aarch64-unknown-linux-gnu").target_flags
  end

  def test_for_another_target_rustc_links_with_the_hosts_lld
    rustlib(gcc_ld: true) do |host_libdir, folder|
      target_libdir("libstd-0123abcd.so") do |dir|
        built = cross_toolchain(dir, host_libdir:)

        assert_equal ["-C", "prefer-dynamic", "-C", "link-arg=-fuse-ld=lld", "-C", "link-arg=-B#{folder}"], built.rustc_args
      end
    end
  end

  # +vars+ in the environment, and nothing that gives a target besides them,
  # for the length of the block.
  private def environment(vars)
    names = %w[CARGO_BUILD_TARGET RUST_TARGET CARGO_HOME]
    before = ENV.to_h.slice(*names)
    Dir.mktmpdir("ferro-std-cargo-home") do |home|
      names.each { |name| ENV.delete(name) }
      ENV.update({ "CARGO_HOME" => home }.merge(vars))
      yield home
    end
  ensure
    names.each { |name| ENV[name] = before[name] }
  end

  private def machine(**given)
    FerroStdToolchain.of(rustc: "rustc-that-is-missing", windows_x64: false, path: "", host_os: "linux", **given)
  end

  def test_the_target_is_the_one_cargo_or_rb_sys_was_given
    environment("CARGO_BUILD_TARGET" => MUSL, "RUST_TARGET" => GLIBC) { assert_equal MUSL, machine.target }
    environment("RUST_TARGET" => MUSL) { assert_equal MUSL, machine.target }
    environment("CARGO_BUILD_TARGET" => "") { assert_nil machine.target }
    environment({}) do |home|
      File.write(File.join(home, "config.toml"), "[build]\ntarget = \"#{MUSL}\"\n")

      assert_equal MUSL, machine.target
    end
  end

  def test_a_target_given_for_musl_is_told_by_its_name
    environment("CARGO_BUILD_TARGET" => MUSL) { assert_equal %w[-C target-feature=-crt-static], machine.target_flags }
  end

  # Puts on a child's load path an rb_sys that keeps what rb_sys documents for
  # an extconf.rb, create_rust_makefile with its block and the configuration's
  # target, and has renamed the class that read the target.
  private def another_release_of_rb_sys
    Dir.mktmpdir("ferro-std-rb_sys") do |dir|
      FileUtils.mkdir_p(File.join(dir, "rb_sys"))
      File.write(File.join(dir, "rb_sys", "cargo_builder.rb"), "raise LoadError, %(rb_sys renamed its builder)\n")
      File.write(File.join(dir, "rb_sys", "mkmf.rb"), <<~RUBY)
        def create_rust_makefile(_name)
          yield Struct.new(:target).new(#{MUSL.dump})
          File.write("Makefile", "")
        end
      RUBY
      yield dir
    end
  end

  def test_the_target_is_taken_from_what_rb_sys_documents_alone_and_nothing_is_written
    another_release_of_rb_sys do |dir|
      output, error, status = in_child(<<~RUBY)
        $LOAD_PATH.unshift(#{dir.dump})
        require #{File.join(ROOT, 'ext', 'ferro_std', 'toolchain').dump}
        Dir.chdir(#{dir.dump})
        puts FerroStdToolchain.of(rustc: "rustc-that-is-missing", windows_x64: false, path: "").target
        puts File.exist?("Makefile")
      RUBY

      assert status.success?, error
      assert_equal "#{MUSL}\nfalse\n", output
    end
  end

  def test_this_machine_given_its_own_target_builds_as_without_one
    host = FerroStdToolchain.host_of(ENV.fetch("RUSTC", "rustc"))
    built = FerroStdToolchain.of(windows_x64: false, path: "", given_target: host)

    assert_nil built.check!
    assert_equal host, built.target
  end

  def test_this_machine_asked_for_a_target_it_has_not_installed_is_told_to_add_it
    built = FerroStdToolchain.of(windows_x64: false, path: "", given_target: "mips-unknown-linux-gnu")
    error = assert_raises(FerroStdToolchain::Refused) { built.check! }

    assert_includes error.message, "rustup target add mips-unknown-linux-gnu"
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
