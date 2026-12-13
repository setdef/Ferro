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

# Tests the watchdog every test process loads, on a throwaway suite run in
# its own process with a one-second limit.
class TestTestWatchdog < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)

  # A folder in /dev/shm, which is memory, where there is one, and else in the
  # system's temporary folder. A child that creates or appends to a file on
  # the disk the pre-push hook saturates waits for it, and these children
  # create the lock and write the log inside a test whose limit is 2 s: one
  # held its test for 18 s that way (setdef/Ferro#334, setdef/Ferro#369).
  private def in_memory_dir(&)
    parent = File.writable?("/dev/shm") ? "/dev/shm" : Dir.tmpdir
    Dir.mktmpdir("ferro-memory-lock", parent, &)
  end

  # Four workers, so parallel tests run together on a machine with one core.
  private def run_suite(body, env = {})
    script = %(require "tasks/test_watchdog"; require "minitest/autorun"; class TestFixture < Minitest::Test; #{body}; end)
    Open3.capture2e({ "FERRO_TEST_TIMEOUT" => "1", "MT_CPU" => "4" }.merge(env), RbConfig.ruby, "-I", ROOT, "-e", script, chdir: ROOT)
  end

  def test_a_hanging_test_fails_by_name_with_every_threads_backtrace
    output, status = run_suite("def test_hangs; sleep 30; end")

    refute_predicate status, :success?
    assert_includes output, "TestFixture#test_hangs did not finish within 1 s"
    assert_operator Float(output[/it has run (\d+\.\d) s/, 1]), :>=, 1.0
    assert_match(/in 'Kernel#sleep'/, output)
  end

  # The pre-push hook shows only the last 60 lines of a failed run, and a
  # backtrace for each idle Minitest worker (about 17 threads, 3 lines
  # each) pushed the test's name out of them. The workers wait on their
  # queue whatever hung, so they are counted, not listed, and the name
  # stays in a tail.
  def test_idle_minitest_workers_are_counted_not_listed_so_a_tail_keeps_the_name
    output, = run_suite("def test_hangs; sleep 30; end")

    refute_match(/Thread::Queue#pop/, output)
    assert_match(/\d+ idle Minitest workers/, output)
    assert_includes output.lines.last(15).join, "TestFixture#test_hangs did not finish within 1 s"
  end

  # A parallel suite runs tests on several threads at once, and a hung test
  # that another test's start or finish had replaced in a shared slot went
  # unnamed.
  def test_a_hanging_test_is_named_while_another_parallel_test_starts_and_finishes
    body = "parallelize_me!; def test_hangs; sleep 5; end; def test_quick; sleep 0.3; end"

    output, status = run_suite(body)

    refute_predicate status, :success?
    assert_includes output.lines.last.to_s, "TestFixture#test_hangs did not finish within 1 s"
    refute_includes output, "test_quick did not finish"
  end

  def test_every_test_past_the_limit_is_named_each_with_its_own_thread
    body = "parallelize_me!; def test_a; sleep 5; end; def test_b; sleep 5; end"

    output, = run_suite(body)

    %w[test_a test_b].each do |name|
      assert_includes output.lines.last(2).join, "TestFixture##{name} did not finish within 1 s."
      assert_match(/TestFixture##{name} did not finish.*Its thread:\n#<Thread:.*\n.*in 'Kernel#sleep'/, output)
    end
  end

  # The guard names every test past its limit, the one that holds the VM
  # lock and the ones queued behind it, then kills the process it guards,
  # which then reports that it failed, so the run that waits for it fails.
  def test_the_guard_names_every_late_test_and_kills_the_process
    victim = Process.spawn(RbConfig.ruby, "-e", "sleep 30")
    commands, writer = IO.pipe
    reader, printed = IO.pipe
    guard = Process.spawn(RbConfig.ruby, File.join(ROOT, "tasks/test_watchdog_guard.rb"), victim.to_s, "0.5",
      :in => commands, %i[out err] => printed)
    [commands, printed].each(&:close)
    writer.puts("start 1 0 TestFixture#test_a", "start 2 0 TestFixture#test_b", "start 3 0 TestFixture#test_c", "done 3")
    output = reader.read
    Process.wait(guard)
    _, killed = Process.wait2(victim)

    assert_includes output, "TestFixture#test_a did not finish"
    assert_includes output, "TestFixture#test_b did not finish"
    refute_includes output, "test_c"
    refute_predicate killed, :success?
  ensure
    writer&.close
  end

  # Each test gets the whole limit from its own start, however long the
  # tests before it took together.
  def test_the_limit_is_per_test_and_never_ends_one_early
    tests = Array.new(3) { |n| "def test_#{n}; sleep 0.7; assert true; end" }.join("; ")

    output, status = run_suite(tests)

    assert_predicate status, :success?, output
    assert_includes output, "3 runs, 3 assertions, 0 failures"
  end

  # Two test processes, as two gems' tests are in the gate, each hold the
  # memory lock for 1.5 s inside a test, under a limit of 2 s. They must not
  # hold it together, and the one that waits must not be ended for the wait,
  # which with its own 1.5 s would pass the limit.
  def test_one_process_waits_for_the_memory_lock_and_the_wait_is_not_its_tests_time
    in_memory_dir do |dir|
      log = File.join(dir, "log")
      body = "def test_holds; TestWatchdog.exclusive_memory(0.5) { " \
        "File.write(#{log.dump}, \"in\\n\", mode: \"a\"); sleep 1.5; File.write(#{log.dump}, \"out\\n\", mode: \"a\") }; assert true; end"
      env = { "FERRO_MEMORY_LOCK" => File.join(dir, "lock"), "FERRO_TEST_TIMEOUT" => "2" }

      runs = Array.new(2) { Thread.new { run_suite(body, env) } }.map(&:value)

      runs.each { |output, status| assert_predicate status, :success?, output }
      assert_equal "in\nout\nin\nout\n", File.read(log)
    end
  end

  # Two gates on one computer can run in two checkouts, two clones or two
  # worktrees, each with a HOME and a temporary folder of its own, and
  # their tests that hold gigabytes must still take turns
  # (setdef/Ferro#394). Each copy of the watchdog here stands in for one
  # checkout's.
  def test_the_memory_lock_is_one_file_for_every_checkout_whatever_its_home_and_temporary_folder
    Dir.mktmpdir("ferro-checkouts") do |dir|
      locks = %w[one two].map { |name| memory_lock_in_checkout(File.join(dir, name)) }

      assert_equal locks.first, locks.last
      refute locks.first.start_with?(dir), "#{locks.first} is inside a checkout or its HOME or temporary folder"
    end
  end

  # The default lock of a copy of the watchdog in +checkout+, which a
  # Ruby started there reads with a HOME and temporary folder of the
  # checkout's and no FERRO_MEMORY_LOCK. It loads Minitest, which the
  # watchdog needs, without RubyGems or Bundler.
  private def memory_lock_in_checkout(checkout)
    FileUtils.mkdir_p([File.join(checkout, "tasks"), File.join(checkout, "home"), File.join(checkout, "tmp")])
    FileUtils.cp(%w[test_watchdog.rb test_watchdog_guard.rb termination.rb].map { |file| File.join(ROOT, "tasks", file) },
      File.join(checkout, "tasks"))
    temporary = File.join(checkout, "tmp")
    env = { "FERRO_MEMORY_LOCK" => nil, "RUBYOPT" => "--disable-gems", "HOME" => File.join(checkout, "home") }
    env.merge!(%w[TMPDIR TMP TEMP].to_h { |name| [name, temporary] })
    libs = [*Gem.loaded_specs.fetch("minitest").full_require_paths, checkout].flat_map { |path| ["-I", path] }
    script = %(require "tasks/test_watchdog"; print TestWatchdog::MEMORY_LOCK)
    output, status = Open3.capture2e(env, RbConfig.ruby, *libs, "-e", script, chdir: checkout)
    assert_predicate status, :success?, output
    File.expand_path(output)
  end

  # The lock is a file's, so a test process that ends while it holds the
  # lock, killed at its limit, frees it for the next.
  def test_a_process_ended_while_it_holds_the_memory_lock_frees_it
    in_memory_dir do |dir|
      env = { "FERRO_MEMORY_LOCK" => File.join(dir, "lock") }
      hung, = run_suite("def test_hangs; TestWatchdog.exclusive_memory(0.5) { sleep 30 }; end", env)
      output, status = run_suite("def test_takes_it; TestWatchdog.exclusive_memory(0.5) { assert true }; end", env)

      assert_includes hung, "TestFixture#test_hangs did not finish within 4 s"
      assert_predicate status, :success?, output
    end
  end

  # A child that holds gigabytes has the longer limit too, or it fails
  # before the watchdog does (setdef/Ferro#481). The lock gives the block
  # that limit, from the child's usual one.
  def test_the_memory_lock_gives_its_block_the_allowance_times_the_childs_usual_limit
    in_memory_dir do |dir|
      env = { "FERRO_MEMORY_LOCK" => File.join(dir, "lock") }
      body = "def test_limit; TestWatchdog.exclusive_memory(0.5) { |limit| assert_equal 0.5 * TestWatchdog::MEMORY_ALLOWANCE, limit }; end"
      output, status = run_suite(body, env)

      assert_predicate status, :success?, output
      assert_includes output, "1 runs, 1 assertions, 0 failures"
    end
  end

  # A test that holds gigabytes runs as long as the load stretches it: its
  # child took 2.9 s alone and 29 s beside four busy loops for each hardware
  # thread (setdef/Ferro#480). So once it holds the lock, its limit is
  # MEMORY_ALLOWANCE times the usual one, here 4 s.
  def test_a_test_holding_the_memory_lock_has_the_longer_limit_from_the_moment_it_takes_it
    in_memory_dir do |dir|
      env = { "FERRO_MEMORY_LOCK" => File.join(dir, "lock") }
      output, status = run_suite("def test_slow; sleep 0.7; TestWatchdog.exclusive_memory(0.5) { sleep 2.5 }; assert true; end", env)

      assert_predicate status, :success?, output
    end
  end
end
