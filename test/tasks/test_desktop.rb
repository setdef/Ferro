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
require "tasks/desktop"

# Tests Desktop (docs/contributors/design/gate.md, "The desktop tests"): the variable that lets a test process use the
# desktop, the guard that refuses the desktop to every other process, the
# skip where there is no desktop session, and launchd's answer on macOS,
# which a stand-in for launchctl gives on every system.
class TestDesktop < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)

  def test_only_one_lets_a_process_use_the_desktop
    assert Desktop.allowed?("FERRO_DESKTOP" => "1")
    refute Desktop.allowed?({})
    refute Desktop.allowed?("FERRO_DESKTOP" => "0")
    refute Desktop.allowed?("FERRO_DESKTOP" => "true")
  end

  def test_a_test_process_gets_the_variable_only_for_desktop_tests
    assert_equal({ "FERRO_DESKTOP" => "1" }, Desktop.run_env(true))
    assert_equal({ "FERRO_DESKTOP" => nil }, Desktop.run_env(false))
  end

  # A stand-in for a binding's class, whose method stands for a way onto
  # the desktop.
  private def binding_class
    Class.new do
      def self.open(name, size: 1)
        "opened #{name} at #{size}"
      end
    end
  end

  def test_outside_a_desktop_run_a_guarded_method_raises_naming_what_it_does
    klass = binding_class
    Desktop.guard(klass.singleton_class, :open, "open shows a window", {})

    error = assert_raises(Desktop::Outside) { klass.open("a", size: 2) }
    assert_equal "open shows a window, so only a desktop test may call it. Move the test to the gem's test/desktop/, " \
      "which the desktop tasks run with FERRO_DESKTOP=1 (docs/contributors/design/gate.md, \"The tripwire\").", error.message
    assert Desktop.guarded?(klass.singleton_class, :open)
  end

  def test_in_a_desktop_run_a_guarded_method_runs
    klass = binding_class
    Desktop.guard(klass.singleton_class, :open, "open shows a window", "FERRO_DESKTOP" => "1")

    assert_equal "opened a at 2", klass.open("a", size: 2)
    refute Desktop.guarded?(klass.singleton_class, :open)
  end

  # A guard given a block lets the method run, with its arguments, while
  # the block answers true, as a suite's stand-in for the session's
  # service is running, and refuses it otherwise.
  def test_a_guard_lets_a_method_run_while_its_stand_in_runs
    klass = binding_class
    running = false
    Desktop.guard(klass.singleton_class, :open, "open shows a window", {}) { running }

    assert_raises(Desktop::Outside) { klass.open("a", size: 2) }
    running = true

    assert_equal "opened a at 2", klass.open("a", size: 2)
    assert Desktop.guarded?(klass.singleton_class, :open)
  end

  def test_a_method_no_guard_refused_is_not_guarded
    refute Desktop.guarded?(binding_class.singleton_class, :open)
    refute Desktop.guarded?(String, :upcase)
  end

  # Runs a throwaway suite in its own process, which loads the desktop
  # tasks' prelude, with launchd's answer replaced by +reason+.
  private def run_suite(reason, body)
    script = <<~RUBY
      require "tasks/desktop"
      require "minitest/autorun"
      Desktop.define_singleton_method(:session_unavailable_reason) { #{reason.inspect} }
      Desktop.skip_each_test_without_a_session
      class TestFixture < Minitest::Test
        #{body}
      end
    RUBY
    Open3.capture2e(RbConfig.ruby, "-I", ROOT, "-e", script, "--", "--verbose", chdir: ROOT)
  end

  # Each test skips before its setup, so a teardown that needs what setup
  # made does not run either, and the skip names the reason.
  def test_without_a_session_each_test_skips_before_its_setup_naming_the_reason
    body = <<~RUBY
      def setup; puts "setup ran"; end
      def teardown; puts "teardown ran"; end
      def test_one; puts "test ran"; end
      def test_two; puts "test ran"; end
    RUBY
    output, status = run_suite("no desktop here", body)

    assert_predicate status, :success?, output
    assert_includes output, "2 runs, 0 assertions, 0 failures, 0 errors, 2 skips"
    assert_equal 2, output.scan("no desktop here").size, output
    refute_match(/setup ran|teardown ran|test ran/, output)
  end

  def test_with_a_session_each_test_runs
    output, status = run_suite(nil, "def setup; puts 'setup ran'; end; def test_one; assert true; end")

    assert_predicate status, :success?, output
    assert_includes output, "1 runs, 1 assertions, 0 failures, 0 errors, 0 skips"
    assert_includes output, "setup ran"
  end

  # A daemon's session has no window server.
  def test_a_session_that_is_not_aqua_is_named
    assert_equal 'no macOS GUI session (launchctl managername is "System", not "Aqua")', Desktop.no_session_reason("System")
    assert_equal 'no macOS GUI session (launchctl managername is "", not "Aqua")', Desktop.no_session_reason("")
    assert_nil Desktop.no_session_reason("Aqua")
  end

  # A stand-in for launchctl managername, which prints +name+ and logs
  # each time it is asked, and the log.
  private def managername(name)
    log = File.join(@dir, "asked")
    [[RbConfig.ruby, "--disable-gems", "-e", "File.write(ARGV[0], 'x', mode: 'a'); print ARGV[1]", log, name], log]
  end

  def setup
    @dir = Dir.mktmpdir("desktop")
  end

  def teardown
    FileUtils.rm_rf(@dir)
  end

  def test_off_macos_no_session_is_missing_and_launchd_is_not_asked
    command, log = managername("System")

    assert_nil Desktop::Session.new(host_os: "linux-gnu", managername: command).unavailable_reason
    assert_nil Desktop::Session.new(host_os: "mingw-ucrt", managername: command).unavailable_reason
    refute_path_exists log
  end

  def test_on_macos_the_answer_is_launchds_and_is_asked_once
    command, log = managername("System")
    session = Desktop::Session.new(host_os: "darwin27", managername: command)

    assert_equal Desktop.no_session_reason("System"), session.unavailable_reason
    assert_same session.unavailable_reason, session.unavailable_reason
    assert_equal "x", File.read(log)
  end

  def test_on_macos_a_gui_session_is_no_reason
    command, = managername("Aqua")

    assert_nil Desktop::Session.new(host_os: "darwin27", managername: command).unavailable_reason
  end

  def test_launchctl_is_what_names_the_session
    assert_equal %w[launchctl managername], Desktop::Session::MANAGERNAME
  end

  # This process's answer is the session's it runs in, kept for every test.
  def test_this_process_asks_once_for_its_own_session
    assert_same Desktop.session_unavailable_reason, Desktop.session_unavailable_reason
  end
end
