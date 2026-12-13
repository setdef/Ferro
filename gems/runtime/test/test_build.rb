# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"
require_relative "../ext/ferro_runtime/build"

# How an extension builds on the runtime's library: a gem that links it
# holds a copy of the runtime's crates at their paths in the runtime
# (gems/runtime/docs/contributors/design.md, "A gem that links the
# library"), and its extconf.rb runs Cargo as the runtime's does.
class TestBuild < Minitest::Test
  include RuntimeSuite

  def setup
    @dir = Dir.mktmpdir("ferro-runtime-build")
  end

  def teardown
    FileUtils.remove_entry(@dir)
  end

  private def write(path, text, time: nil)
    file = File.join(@dir, path)
    FileUtils.mkdir_p(File.dirname(file))
    File.write(file, text)
    File.utime(time, time, file) if time
    file
  end

  def test_the_shared_crates_are_the_library_and_its_magnus
    assert_equal %w[ext/ferro_runtime_core vendor/magnus_runtime], FerroRuntimeBuild::SHARED
    FerroRuntimeBuild::SHARED.each { |folder| assert_path_exists File.join(ROOT, folder, "Cargo.toml") }
  end

  def test_a_copy_lands_at_the_same_path_and_keeps_each_files_time
    old = Time.at(1_700_000_000)
    write("runtime/ext/core/src/lib.rs", "// lib\n", time: old)
    FerroRuntimeBuild.copy(File.join(@dir, "runtime"), %w[ext/core], File.join(@dir, "gem"))

    copied = File.join(@dir, "gem/ext/core/src/lib.rs")

    assert_equal "// lib\n", File.read(copied)
    assert_equal old, File.mtime(copied)
  end

  # Cargo tracks a path package's files by their times, so a copy that
  # matches is left alone, and one that differs is replaced whole.
  def test_a_matching_copy_is_left_and_a_stale_one_replaced
    write("runtime/ext/core/src/lib.rs", "// lib\n")
    FerroRuntimeBuild.copy(File.join(@dir, "runtime"), %w[ext/core], File.join(@dir, "gem"))
    later = Time.at(1_800_000_000)
    File.utime(later, later, File.join(@dir, "gem/ext/core/src/lib.rs"))
    FerroRuntimeBuild.copy(File.join(@dir, "runtime"), %w[ext/core], File.join(@dir, "gem"))

    assert_equal later, File.mtime(File.join(@dir, "gem/ext/core/src/lib.rs"))

    write("gem/ext/core/stray.rs", "// stray\n")
    write("runtime/ext/core/src/lib.rs", "// changed\n")
    FerroRuntimeBuild.copy(File.join(@dir, "runtime"), %w[ext/core], File.join(@dir, "gem"))

    assert_equal "// changed\n", File.read(File.join(@dir, "gem/ext/core/src/lib.rs"))
    refute_path_exists File.join(@dir, "gem/ext/core/stray.rs")
  end

  def test_a_missing_folder_is_refused
    error = assert_raises(FerroRuntimeBuild::Refused) do
      FerroRuntimeBuild.copy(File.join(@dir, "runtime"), %w[ext/core], File.join(@dir, "gem"))
    end

    assert_includes error.message, "ext/core"
  end

  # The runtime's own build and a dependent's run `cargo build` in the
  # gem's workspace, --locked.
  def test_the_makefiles_cargo_command_names_the_workspace_and_the_extra_arguments
    makefile = write("Makefile", "all:\n\tcargo build --target-dir x\n")
    FerroRuntimeBuild.new(@dir, toolchain: nil).finish_makefile!(makefile)

    assert_equal "all:\n\t$(CARGO) build $(RB_SYS_EXTRA_CARGO_ARGS) --manifest-path $(RB_SYS_CARGO_MANIFEST_DIR)/Cargo.toml " \
      "--target-dir x\n", File.read(makefile)
  end

  def test_a_makefile_without_rb_syss_command_is_refused
    makefile = write("Makefile", "all:\n\tcargo rustc\n")

    assert_raises(FerroRuntimeBuild::Refused) { FerroRuntimeBuild.new(@dir, toolchain: nil).finish_makefile!(makefile) }
  end

  # A dependent compares its rustc with the one the runtime it found names.
  def test_rustc_is_the_one_the_runtime_names
    assert_equal Ferro::Runtime::RUSTC, FerroRuntimeBuild.new(ROOT, toolchain: nil).rustc
  end
end
