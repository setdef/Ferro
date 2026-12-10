# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

require "test_helper"
require "fileutils"
require "open3"
require "rbconfig"
require "tmpdir"
require_relative "../../tasks/memory_tmpdir"

# Tests the launcher that gives the tooling's tests a temporary folder in
# memory (docs/contributors/design/gate.md, "Tests under the hook's
# load"): a fresh folder of its own, deleted when the tests end, and the
# temporary folder as it is where the system has no memory folder.
class TestMemoryTmpdir < Minitest::Test
  # Ruby code that kills the process it runs in as the watchdog's guard
  # kills a hanging test process (tasks/termination.rb), and so as a
  # failure on every system. It sleeps on, since a kill on Windows only
  # starts the process's end.
  KILL_SELF = %(require #{File.expand_path('../../tasks/termination', __dir__).dump}; Termination.kill($$); sleep).freeze

  def setup
    @root = Dir.mktmpdir("memory-tmpdir")
    @memory = File.join(@root, "memory")
    FileUtils.mkdir_p(@memory)
  end

  def teardown
    FileUtils.remove_entry(@root)
  end

  # Runs +source+ as Ruby code in a child, started as the launcher starts a
  # command, and answers what it printed and how it ended.
  private def launch(source, memory: @memory, env: {})
    reader, writer = IO.pipe
    status = MemoryTmpdir.run([RbConfig.ruby, "-e", source], memory:, env:, out: writer)
    writer.close
    [reader.read, status]
  ensure
    reader&.close
  end

  def test_the_child_gets_a_new_folder_in_memory_as_its_temporary_folder
    printed, status = launch(%(require "tmpdir"; print Dir.tmpdir))

    assert_predicate status, :success?
    assert_equal @memory, File.dirname(printed)
  end

  def test_the_folder_is_empty_when_the_child_starts
    printed, = launch(%(print Dir.children(ENV.fetch("TMPDIR")).size))

    assert_equal "0", printed
  end

  def test_the_folder_and_what_the_child_wrote_in_it_are_gone_when_the_child_ends
    launch(%(File.write(File.join(ENV.fetch("TMPDIR"), "scratch"), "x")))

    assert_empty Dir.children(@memory)
  end

  # The test watchdog ends a hanging test process without letting it clean
  # up (tasks/test_watchdog.rb), so the launcher does.
  def test_the_folder_is_gone_when_the_child_is_killed_and_so_never_cleans_up
    _, status = launch(%(File.write(File.join(ENV.fetch("TMPDIR"), "scratch"), "x"); #{KILL_SELF}))

    refute_predicate status, :success?
    assert_empty Dir.children(@memory)
  end

  def test_the_child_s_status_is_the_answer
    _, status = launch("exit 3")

    assert_equal 3, status.exitstatus
  end

  def test_each_run_gets_a_folder_of_its_own
    first, = launch(%(print ENV.fetch("TMPDIR")))
    second, = launch(%(print ENV.fetch("TMPDIR")))

    refute_equal first, second
  end

  def test_the_temporary_folder_stays_as_it_is_where_there_is_no_memory_folder
    absent = File.join(@root, "no-such-folder")
    printed, status = launch(%(print ENV.fetch("TMPDIR", "none")), memory: absent, env: { "TMPDIR" => "kept" })

    assert_predicate status, :success?
    assert_equal "kept", printed
    refute_path_exists absent
  end

  def test_the_variable_stays_unset_where_there_is_no_memory_folder
    printed, = launch(%(print ENV.fetch("TMPDIR", "none")), memory: File.join(@root, "no-such-folder"), env: { "TMPDIR" => nil })

    assert_equal "none", printed
  end

  # The launcher as the tasks start it, on this system: in memory where the
  # system has a memory folder, and otherwise the temporary folder it had.
  def test_the_launcher_starts_a_command_and_ends_as_it_does
    out, status = Open3.capture2(*MemoryTmpdir.command([RbConfig.ruby, "-e", %(require "tmpdir"; print Dir.tmpdir; exit 4)]))

    assert_equal 4, status.exitstatus
    if File.writable?(MemoryTmpdir::MEMORY)
      assert_equal MemoryTmpdir::MEMORY, File.dirname(out)
    else
      assert_equal Dir.tmpdir, out
    end
  end

  def test_the_launcher_ends_as_a_killed_command_does
    _, status = Open3.capture2(*MemoryTmpdir.command([RbConfig.ruby, "-e", KILL_SELF]))

    refute_predicate status, :success?
  end
end
