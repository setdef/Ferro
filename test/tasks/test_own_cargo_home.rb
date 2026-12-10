# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

require "test_helper"
require "fileutils"
require "tmpdir"

# Tests OwnCargoHome (test/test_helper.rb) against a CARGO_HOME whose
# package cache another process holds, as the gate's other Cargo processes
# do (setdef/Ferro#369).
class TestOwnCargoHome < Minitest::Test
  include OwnCargoHome

  # What Cargo prints when it starts to wait for the lock.
  WAITING = "Blocking waiting for file lock on package cache"

  # Seconds the other process holds the lock at most, so that a Cargo that
  # waits for it fails the test instead of hanging it.
  HOLD = 3

  def setup
    @root = Dir.mktmpdir("own-cargo-home")
    @crate = File.join(@root, "crate")
    FileUtils.mkdir_p(@crate)
    File.write(File.join(@crate, "Cargo.toml"), %([package]\nname = "crate"\nversion = "0.0.1"\nedition = "2021"\n[lib]\npath = "lib.rs"\n))
    File.write(File.join(@crate, "lib.rs"), "")
  end

  def teardown
    FileUtils.remove_entry(@root)
  end

  def test_cargo_does_not_wait_for_a_process_that_holds_the_shared_home
    shared = File.join(@root, "shared")
    FileUtils.mkdir_p(shared)
    errors = with_cargo_home(shared) do
      use_own_cargo_home(@root)
      holding(shared) { cargo_metadata }
    ensure
      restore_cargo_home
    end

    refute_includes errors, WAITING
  end

  def test_the_shared_home_is_back_once_the_test_is_done
    with_cargo_home("shared") do
      use_own_cargo_home(@root)
      restore_cargo_home

      assert_equal "shared", ENV.fetch("CARGO_HOME")
    end
  end

  def test_no_shared_home_stays_none
    with_cargo_home(nil) do
      use_own_cargo_home(@root)
      restore_cargo_home

      assert_nil ENV.fetch("CARGO_HOME", nil)
    end
  end

  # A disk the hook saturates makes Cargo wait to create a new home
  # (OwnCargoHome), and memory doesn't.
  def test_the_own_home_is_a_new_folder_in_memory_where_the_system_has_some
    memory = File.join(@root, "memory")
    FileUtils.mkdir_p(memory)
    with_cargo_home("shared") do
      use_own_cargo_home(OwnCargoHome.parent(memory))

      assert_equal memory, File.dirname(ENV.fetch("CARGO_HOME"))
      assert_empty Dir.children(ENV.fetch("CARGO_HOME"))
    ensure
      restore_cargo_home
    end
  end

  def test_the_own_home_is_in_the_temporary_folder_where_the_system_has_no_memory_folder
    assert_equal Dir.tmpdir, OwnCargoHome.parent(File.join(@root, "no-such-folder"))
  end

  def test_the_own_home_is_gone_once_the_test_is_done
    with_cargo_home("shared") do
      use_own_cargo_home(@root)
      own = ENV.fetch("CARGO_HOME")
      restore_cargo_home

      refute_path_exists own
    end
  end

  private def with_cargo_home(home)
    before = ENV.fetch("CARGO_HOME", nil)
    ENV["CARGO_HOME"] = home
    yield
  ensure
    ENV["CARGO_HOME"] = before
  end

  # Holds the package cache lock of +home+ from a file of its own, as another
  # Cargo process does, while the block runs, and for HOLD seconds at most.
  private def holding(home)
    File.open(File.join(home, ".package-cache"), File::RDWR | File::CREAT) do |file|
      file.flock(File::LOCK_EX)
      releaser = Thread.new do
        sleep HOLD
        file.flock(File::LOCK_UN)
      end
      yield
    ensure
      releaser&.kill
    end
  end

  # The errors <tt>cargo metadata</tt> prints for the crate, in the
  # CARGO_HOME the environment names.
  private def cargo_metadata
    _, errors, status = Open3.capture3("cargo", "metadata", "--format-version", "1", "--offline", chdir: @crate)

    assert_predicate status, :success?, errors
    errors
  end
end
