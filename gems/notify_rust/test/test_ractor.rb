# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# notify-rust's Notification is Send and Sync, so the extension is marked
# Ractor-safe and a frozen Notification may cross Ractors
# (docs/contributors/design/gems/notify_rust.md, "Ractors"). Without
# rb_ext_ractor_safe, every native call from a non-main Ractor raises
# Ractor::UnsafeError.
#
# On Windows the script runs in a child process, because of the Ruby 4.0
# barrier bug that docs/contributors/design/gems/arboard.md describes ("Ruby
# 4.0's Ractor barrier on Windows"): a GC inside a Ractor waits forever while
# the main Ractor has a sleeping thread, and Minitest and the watchdog keep
# some. Elsewhere it runs in this process.
class TestRactor < Minitest::Test
  include NotifySuite

  private def run_script(script)
    return in_child(script).first if PLATFORM == :windows

    experimental = Warning[:experimental]
    Warning[:experimental] = false
    JSON.parse(JSON.generate(eval(script, TOPLEVEL_BINDING)))
  ensure
    Warning[:experimental] = experimental unless PLATFORM == :windows
  end

  def test_another_ractor_reads_a_shared_notification_through_notify_rust
    summary = run_script(<<~RUBY)
      shared = Ractor.make_shareable(Ferro::NotifyRust::Notification.new.summary("shared").freeze)
      Ractor.new(shared) { |notification| [notification.summary, notification.finalize.body("copied").body] }.value
    RUBY

    assert_equal %w[shared copied], summary
  end

  def test_another_ractor_builds_notifications_and_converts_values
    built = run_script(<<~RUBY)
      Ractor.new do
        [Ferro::NotifyRust::Notification.new.summary("built").timeout(0).timeout.debug,
          Ferro::NotifyRust::Timeout.from_str("42").to_a, Ractor.shareable?(Ferro::NotifyRust::Hint::Custom.new("k", "v"))]
      end.value
    RUBY

    assert_equal ["Never", [42], true], built
  end

  # An unfrozen notification never crosses Ractors itself: passing one to
  # Ractor.new hands the other Ractor its own copy, which changes apart
  # from the original, as Rust's Clone and Send let a thread take one. Ruby
  # 4.0 makes the copy with clone, and Ruby 4.1 through the Marshal hooks
  # _dump_data and _load_data, which a typed data object needs to cross
  # there at all.
  def test_an_unfrozen_notification_reaches_another_ractor_as_its_own_copy
    outcome = run_script(<<~RUBY)
      original = Ferro::NotifyRust::Notification.new.summary("original")
      changed = Ractor.new(original) { |copy| copy.summary("changed").summary }.value
      [changed, original.summary]
    RUBY

    assert_equal %w[changed original], outcome
  end

  # Ruby 4.0 never calls the hooks for a Ractor, so this drives them as Ruby
  # 4.1 does, on every Ruby: the dump is shareable, so it crosses by
  # reference, and the load copies it into the object the receiving Ractor
  # allocated, as initialize_copy does. Marshal, which calls the same hook,
  # still refuses a notification in the words it used before: notify-rust
  # gives a Notification no serialized form.
  def test_a_notifications_ractor_hooks_copy_it_as_clone_does
    notification = Ferro::NotifyRust::Notification
    original = notification.new.summary("original")
    snapshot = original.__send__(:_dump_data)

    assert Ractor.shareable?(snapshot)
    copy = notification.allocate
    copy.__send__(:_load_data, snapshot)

    assert_equal "original", copy.summary
    copy.summary("changed")

    assert_equal "original", original.summary
    assert_raises(FrozenError) { notification.new.freeze.__send__(:_load_data, snapshot) }
    assert_raises(TypeError) { notification.allocate.__send__(:_load_data, "original") }
    assert_equal "no _dump_data is defined for class Ferro::NotifyRust::Notification",
      assert_raises(TypeError) { Marshal.dump(original) }.message
  end

  # A shared notification is frozen, so no Ractor can reset it by running
  # initialize again, which would change it under every other Ractor.
  def test_another_ractor_cannot_reinitialize_a_shared_notification
    outcome = run_script(<<~RUBY)
      shared = Ractor.make_shareable(Ferro::NotifyRust::Notification.new.summary("x").freeze)
      refused = Ractor.new(shared) do |notification|
        notification.__send__(:initialize)
        :reset
      rescue FrozenError => e
        e.class.name
      end.value
      [refused, shared.summary]
    RUBY

    assert_equal %w[FrozenError x], outcome
  end

  # Ractors reading one shared notification contend for its lock. Ruby
  # values are made only after the lock is released: an allocation under
  # it could start a garbage collection that waits for a Ractor blocked in
  # the lock, and the process would hang. A child that does not finish is
  # killed and fails the test.
  def test_ractors_reading_one_shared_notification_finish
    result, = in_child(<<~RUBY)
      shared = Ractor.make_shareable(Ferro::NotifyRust::Notification.new.summary("Shared").body("x" * 100).action("a", "A"))
      4.times.map do
        Ractor.new(shared) do |notification|
          5_000.times { notification.summary; notification.body; notification.actions; notification.timeout }
          notification.summary
        end
      end.map(&:value)
    RUBY

    assert_equal ["Shared"] * 4, result
  end
end
