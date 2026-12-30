# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"
require "bounded_child"
require "rbconfig"
require "tmpdir"
require_relative "test_gvl"

# Ctrl-C ends a wait for the clipboard on every system, and on Linux a write
# that waits for the next copy (Ferro::Arboard::Clipboard and
# SetExtLinux#wait in sig/). This file runs on Linux and macOS, the systems
# its ways of pressing Ctrl-C and holding the clipboard have been run on.
# Windows has the wait too, and no test here presses Ctrl-C on it
# (setdef/Ferro#558).
return unless %i[linux macos].include?(ClipboardSuite::PLATFORM)

# Each test presses Ctrl-C on a child Ruby, so a wait that it does not end
# fails the test rather than hanging the suite.
class TestCtrlC < Minitest::Test
  include ClipboardSuite

  # Seconds a child gets, well within the 60 the test watchdog allows a test
  # (tasks/test_watchdog.rb).
  CHILD_LIMIT = 30

  # A child's first lines. It gives Ctrl-C the handling a program started
  # from a terminal has, whatever the test runner inherited, and defines
  # press_ctrl_c_on_the_wait, which presses Ctrl-C once the main thread
  # sleeps in a call of the clipboard's that released Ruby's lock.
  #
  # It presses it from another thread, since Ruby's Process.kill on the main
  # thread queues a signal for its own process without sending one
  # (signal.c, rb_f_kill, at Ruby v4.0.9).
  CTRL_C = <<~RUBY
    require "ferro/arboard"
    $stdout.sync = true
    Signal.trap(:INT, "DEFAULT")

    def press_ctrl_c_on_the_wait(clipboard)
      main = Thread.current
      before = clipboard.__send__(:native_gvl_releases)
      Thread.new do
        Thread.pass until clipboard.__send__(:native_gvl_releases) > before && main.status == "sleep"
        yield if block_given?
        Process.kill(:INT, Process.pid)
      end
    end
  RUBY

  # The exit status and the output of a child Ruby that runs +script+ after
  # CTRL_C. It bundles nothing: nearly all of a child's time is Ruby starting,
  # which Bundler makes several times longer on a loaded machine, and the
  # child's time limit counts it.
  private def in_child(dir, script)
    path = File.join(dir, "child.rb")
    File.write(path, child_script("#{CTRL_C}\n#{script}"))
    includes = LIBS.flat_map { |lib| ["-I", lib] }
    BoundedChild.run(UNBUNDLED, RbConfig.ruby, *includes, path, limit: CHILD_LIMIT)
  end

  private def assert_printed(expected, script)
    Dir.mktmpdir("ferro-ctrl-c") do |dir|
      status, output = in_child(dir, script)
      refute_nil status, output
      assert_predicate status, :success?, output
      assert_equal expected, output.lines(chomp: true), output
    end
  end

  # Lines that start a call on another thread which keeps the turn of
  # +clipboard+ until +release+ is called. On Linux it is a write that
  # waits, which the process's exit ends. macOS has no such write, so it is
  # a read from the owner that supplies late, and +release+ ends the owner.
  private def holder(dir)
    return <<~RUBY if PLATFORM == :linux
      probe = Ferro::Arboard::Clipboard.new
      holder = Thread.new { clipboard.set.wait.text("held") }
      Thread.pass until (probe.get_text rescue nil) == "held"
      release = -> {}
    RUBY

    path = File.join(dir, "owner.js")
    File.write(path, unending_owner)
    <<~RUBY
      owner = IO.popen(["osascript", "-l", "JavaScript", #{path.dump}], err: File::NULL)
      owner.gets == "ready\\n" or abort "the owner never set the clipboard"
      holder = Thread.new { clipboard.get_text rescue nil }
      owner.gets == "asked\\n" or abort "the read never asked the owner"
      release = lambda do
        Process.kill(:KILL, owner.pid)
        holder.join
      end
    RUBY
  end

  # The macOS owner of TestGvl, which says when a read asks it and supplies
  # only after CHILD_LIMIT, so that nothing but +release+ ends the read.
  private def unending_owner
    asked = '$.NSFileHandle.fileHandleWithStandardOutput.writeData($("asked\n").dataUsingEncoding($.NSUTF8StringEncoding));'
    TestGvl::LAZY_OWNERS.fetch(:macos).sub("delay(2);") { "#{asked}\n          delay(#{CHILD_LIMIT * 2});" }
  end

  # A call waits for its turn while another has it: on Linux a call on the
  # same Clipboard, and on macOS any call (SYSTEM_GATE in
  # ext/ferro_arboard_dylib/src/clipboard.rs).
  def test_ctrl_c_ends_a_wait_for_the_clipboard
    Dir.mktmpdir("ferro-ctrl-c-owner") do |dir|
      assert_printed(["interrupted", "the other call still has its turn"], <<~RUBY)
        clipboard = Ferro::Arboard::Clipboard.new
        #{holder(dir)}
        press_ctrl_c_on_the_wait(clipboard)
        begin
          clipboard.get_text
          puts "returned"
        rescue Interrupt
          puts "interrupted"
        end
        puts holder.alive? ? "the other call still has its turn" : "the other call ended"
        release.call
      RUBY
    end
  end

  # Only Linux has a write that waits (SetExtLinux#wait).
  if PLATFORM == :linux
    def test_ctrl_c_ends_a_write_that_waits_and_the_write_goes_on_serving
      assert_printed(["interrupted", "held"], <<~RUBY)
        clipboard = Ferro::Arboard::Clipboard.new
        probe = Ferro::Arboard::Clipboard.new

        press_ctrl_c_on_the_wait(clipboard) { Thread.pass until (probe.get_text rescue nil) == "held" }
        begin
          clipboard.set.wait.text("held")
          puts "returned"
        rescue Interrupt
          puts "interrupted"
        end
        puts probe.get_text
      RUBY
    end
  end
end
