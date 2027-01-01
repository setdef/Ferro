# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# LLVM's unwinder, which the gems link with on Linux with musl, and which
# ferro-std carries there. Each test gives it a toolchain's folder and what
# the C compiler did, since a system without musl builds none
# (gems/std/docs/contributors/design.md, "The unwinder on musl").
class TestUnwinder < Minitest::Test
  include StdSuite

  Status = Struct.new(:success?)

  def setup
    @dir = Dir.mktmpdir("ferro-std-unwinder")
    @commands = []
  end

  def teardown
    FileUtils.rm_rf(@dir)
  end

  private def unwinder(success: true, cc: "musl-cc --sysroot=/musl")
    FerroStdUnwinder.new(archive: "/rust/libunwind.a", cc:, folder: File.join(@dir, "build"), run: lambda { |*command|
      @commands << command
      ["undefined symbol: abort\n", Status.new(success)]
    })
  end

  def test_the_c_compiler_links_the_toolchains_unwinder_under_the_name_std_needs
    library = unwinder.library
    command = @commands.first

    assert_equal File.join(@dir, "build", "libferro_unwinder.so"), library
    assert_equal ["musl-cc", "--sysroot=/musl", "-shared", "-nostdlib", "-o", library], command.first(6)
    assert_includes command, "-Wl,-soname,libgcc_s.so.1"
    assert_equal ["-Wl,--whole-archive", "/rust/libunwind.a", "-Wl,--no-whole-archive", "-lc"], command.last(4)
  end

  def test_the_library_exports_what_the_version_script_lists
    unwinder.library

    script = @commands.first.grep(/version-script/).first.split(",", 3).last

    assert_match(/global:\s+_Unwind_\*;/, File.read(script))
    assert_match(/local:\s+\*;/, File.read(script))
  end

  def test_every_crate_links_with_the_library_which_is_linked_once
    built = unwinder
    flags = built.rustflags

    assert_equal ["-L", "native=#{File.join(@dir, 'build')}", "-l", "dylib=ferro_unwinder"], flags
    assert_equal flags, built.rustflags
    assert_equal 1, @commands.size
  end

  def test_a_link_that_fails_raises_what_the_compiler_printed
    error = assert_raises(RuntimeError) { unwinder(success: false).library }

    assert_includes error.message, "musl-cc --sysroot=/musl"
    assert_includes error.message, "/rust/libunwind.a"
    assert_includes error.message, "undefined symbol: abort"
  end

  # The flags of an unwinder built in +folder+ from a toolchain that has LLVM's,
  # whose C compiler does nothing.
  private def flags_in(folder)
    FileUtils.mkdir_p([folder, File.join(@dir, "self-contained")])
    File.write(File.join(@dir, "self-contained", "libunwind.a"), "")
    File.write(File.join(@dir, "cc.rb"), "")
    Dir.chdir(folder) do
      yield Dir.pwd, FerroStdUnwinder.of(@dir, "#{RbConfig.ruby} --disable-gems #{File.join(@dir, 'cc.rb')}").rustflags
    end
  end

  def test_a_toolchain_with_llvms_unwinder_links_it_in_the_build_folder
    flags_in(File.join(@dir, "ext")) do |build, flags|
      assert_equal "native=#{File.join(build, 'ferro_unwinder')}", flags[1]
    end
  end

  # Cargo splits RUSTFLAGS at spaces.
  def test_a_build_folder_with_a_space_in_its_path_has_the_library_elsewhere
    flags_in(File.join(@dir, "my gems")) do |_, flags|
      folder = flags[1].delete_prefix("native=")

      refute_match(/\s/, folder)
      assert_path_exists folder
      FileUtils.rm_rf(folder)
    end
  end

  def test_a_toolchain_without_llvms_unwinder_has_none
    assert_nil FerroStdUnwinder.of(@dir, "cc")
    assert_nil FerroStdUnwinder.of(nil, "cc")
  end

  def test_only_builds_for_musl_carry_the_unwinder_and_what_loads_the_systems
    musl = RbConfig::CONFIG["host_os"].include?("musl")

    assert_equal musl ? [FerroStdUnwinder::NAME] : [], Dir.glob("libgcc_s*", base: NATIVE)
    assert_equal musl ? ["ferro_std_system_unwinder.so"] : [], Dir.glob("ferro_std_system_unwinder.*", base: NATIVE)
  end
end
