# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0 OR MIT
#++

require "test_helper"

# The lock these tests fork under is Carbon's, which only macOS has, so
# the file runs there and nowhere else.
return unless HotkeySuite::PLATFORM == :macos

# A child forked while another thread of its parent is inside Carbon's lock
# (carbon.rs) inherits the lock held, and no thread of the child will release
# it. The gem does not reset the lock in a child and does not promise that a
# child can use Carbon, but the child's call waits with Ruby's interrupts able
# to end the wait, as a Linux call does
# (gems/global_hotkey/docs/contributors/design.md, "What the gem leaves
# to its caller"). A child that stays in the call fails the test, and the parent
# kills it. The parent holds the lock through the test build's hook, so the
# child is forked while it is held every time, as a loop of manager calls in
# the parent forks one only now and then.
class TestMacosFork < Minitest::Test
  include HotkeySuite

  # How long the parent waits for the child to end, in seconds.
  END_LIMIT = 10

  def test_timeout_ends_a_forked_childs_call_on_the_inherited_lock
    (hung,), = forked_child(<<~RUBY)
      require "timeout"
      begin
        Timeout.timeout(1) { manager.register(hotkey) }
        exit!(1)
      rescue Timeout::Error
        exit!(0)
      end
    RUBY

    refute hung, "the child stayed in the call after Timeout"
  end

  def test_sigint_ends_a_forked_childs_call_on_the_inherited_lock
    (hung, termsig), = forked_child(<<~RUBY, signal: :INT)
      manager.register(hotkey)
      exit!(1)
    RUBY

    refute hung, "the child stayed in the call after SIGINT"
    assert_equal Signal.list.fetch("INT"), termsig
  end

  def test_thread_kill_ends_a_forked_childs_call_on_the_inherited_lock
    (hung,), = forked_child(<<~RUBY)
      waiting = Thread.new { manager.register(hotkey) }
      sleep 0.5
      waiting.kill
      exit!(0) if waiting.join(#{END_LIMIT})
      exit!(1)
    RUBY

    refute hung, "the child stayed in the call after Thread#kill"
  end

  def test_the_exit_ends_a_forked_child_while_a_thread_waits_in_a_call
    (hung,), = forked_child(<<~RUBY)
      Thread.new { manager.register(hotkey) }
      sleep 0.5
      exit(0)
    RUBY

    refute hung, "the child stayed in the call at exit"
  end

  # Forks a child while a thread of the parent holds Carbon's lock, runs
  # +body+ in it with the inherited manager and a hotkey, and with +signal+
  # sends it to the child after a second. Answers whether the child ran
  # past END_LIMIT seconds, which the parent kills, and the signal that
  # ended it, if one did.
  private def forked_child(body, signal: nil)
    in_child(<<~RUBY)
      G = Ferro::GlobalHotkey
      mods = G::Hotkey::Modifiers
      hotkey = G::Hotkey::HotKey.new(
        mods::CONTROL | mods::ALT | mods::SHIFT | mods::META, G::Hotkey::Code::F19
      )
      manager = G::GlobalHotKeyManager.new
      Thread.new { G.const_get(:Native).__send__(:carbon_hold, 2) }
      sleep 0.5
      pid = fork do
        #{body}
      end
      signal = #{signal.inspect}
      if signal
        sleep 1
        Process.kill(signal, pid)
      end
      ended = Thread.new { Process.wait2(pid)[1] }
      status = ended.join(#{END_LIMIT})&.value
      if status.nil?
        Process.kill(:KILL, pid)
        ended.join
      end
      [status.nil?, status&.termsig]
    RUBY
  end
end
