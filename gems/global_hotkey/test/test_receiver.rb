# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0 OR MIT
#++

require "test_helper"

# global-hotkey's event channel, read through crossbeam's methods. No
# hotkey fires in this process, so the channel stays empty; the event
# tests deliver events in child processes.
class TestReceiver < Minitest::Test
  include HotkeySuite

  Receiver = GlobalHotkey::GlobalHotKeyEventReceiver

  private def receiver
    GlobalHotkey::GlobalHotKeyEvent.receiver
  end

  def test_try_recv_raises_empty_with_crossbeams_text
    error = assert_raises(Receiver::TryRecvError::Empty) { receiver.try_recv }

    assert_equal "receiving on an empty channel", error.message
  end

  def test_recv_timeout_times_out_with_crossbeams_text
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    error = assert_raises(Receiver::RecvTimeoutError::Timeout) { receiver.recv_timeout(0.2) }

    assert_equal "timed out waiting on receive operation", error.message
    assert_operator Process.clock_gettime(Process::CLOCK_MONOTONIC) - started, :>=, 0.2
    assert_raises(Receiver::RecvTimeoutError::Timeout) { receiver.recv_timeout(0) }
  end

  # The wait releases the GVL: a spinning thread keeps counting through it.
  def test_a_wait_lets_other_threads_run
    count = 0
    running = true
    spinner = Thread.new { count += 1 while running }
    sleep 0.05
    before = count
    assert_raises(Receiver::RecvTimeoutError::Timeout) { receiver.recv_timeout(0.5) }
    during = count - before
    running = false
    spinner.join

    assert_operator during, :>, 1000, "the spinner barely ran while recv_timeout waited"
  end

  # The unblocking function ends a wait that has no deadline. A wait it
  # could not end would also keep Ruby from exiting, so the wait runs in a
  # child, which reports and leaves with exit!.
  def test_an_interrupt_ends_recv
    message, = in_child(<<~RUBY)
      waiter = Thread.new do
        Ferro::GlobalHotkey::GlobalHotKeyEvent.receiver.recv
      rescue IOError => e
        e.message
      end
      sleep 0.2
      waiter.raise(IOError, "stop waiting")
      message = waiter.join(5) ? waiter.value : "the interrupt did not end the wait"
      $stdout.binmode.write(JSON.generate(message))
      $stdout.flush
      exit!(0)
    RUBY

    assert_equal "stop waiting", message
  end

  def test_thread_kill_ends_recv
    status, = in_child(<<~RUBY)
      waiter = Thread.new { Ferro::GlobalHotkey::GlobalHotKeyEvent.receiver.recv }
      Thread.pass until waiter.status == "sleep"
      waiter.kill
      status = waiter.join(5) ? waiter.status : "the kill did not end the wait"
      $stdout.binmode.write(JSON.generate(status))
      $stdout.flush
      exit!(0)
    RUBY

    assert_equal false, status
  end

  # A wait begun with an interrupt pending that Ruby will not run yet
  # still waits with the GVL released (HotkeySuite::WHILE_RAISING). The
  # helper marks only while the reader sleeps in the wait, so a mark shows
  # it ran during the wait; a wait that held the GVL would run it only
  # after, when the reader no longer sleeps. No event comes here, so the
  # timeout ends each wait. Nothing ends one sooner (a wakeup only restarts
  # it, and a raise stays pending), so the waits run in growing steps that
  # stop at the first mark: a passing run is quick, and the steps total 10 s
  # of scheduling budget for the helper, which costs wall time only when
  # the helper never marks.
  # slow/test_linux_events.rb has the variant an event ends.
  def test_a_wait_begun_while_raising_with_an_interrupt_pending_releases_the_gvl
    (ran_during, outcome), = in_child(<<~RUBY)
      #{WHILE_RAISING}
      native = Ferro::GlobalHotkey.const_get(:Native)
      reader = Thread.current
      ran_during = false
      helper = Thread.new do
        Thread.pass until reader.status == "sleep"
        ran_during = true
      end
      outcome = nil
      [0.5, 1.5, 8].each do |seconds|
        outcome = WhileRaising.run { Thread.current.wakeup; native.receiver_recv(seconds) }
        break if ran_during
      end
      during = ran_during
      helper.kill
      [during, [outcome.first, outcome.last.class.name]]
    RUBY

    assert ran_during, "no other thread ran while the wait waited"
    assert_equal ["error", "Ferro::GlobalHotkey::GlobalHotKeyEventReceiver::RecvTimeoutError::Timeout"], outcome
  end

  # An interrupt that raises nothing (Thread#wakeup) restarts the wait
  # with the deadline it began with, so wakeups arriving throughout do
  # not end the wait early or stretch it (gvl.rs, recv; events.rs,
  # receiver_recv). The lower bound is the check: a restart that ended
  # the wait would be too short, one that took a fresh timeout would
  # never finish before the child limit.
  def test_wakeups_during_recv_timeout_keep_its_deadline
    (elapsed, outcome), = in_child(<<~RUBY)
      reader = Thread.current
      waker = Thread.new do
        loop do
          sleep 0.2
          reader.wakeup
        end
      end
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      outcome = begin
        Ferro::GlobalHotkey::GlobalHotKeyEvent.receiver.recv_timeout(1)
      rescue Exception => e
        e.class.name
      end
      elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
      waker.kill
      [elapsed, outcome]
    RUBY

    assert_equal "Ferro::GlobalHotkey::GlobalHotKeyEventReceiver::RecvTimeoutError::Timeout", outcome
    assert_operator elapsed, :>=, 1
  end

  # A timeout too long for an Instant waits forever, as crossbeam's does,
  # rather than overflow (events.rs, deadline), and an interrupt still
  # ends it.
  def test_a_timeout_too_long_for_the_clock_waits_until_interrupted
    states, = in_child(<<~RUBY)
      waiter = Thread.new do
        Ferro::GlobalHotkey::GlobalHotKeyEvent.receiver.recv_timeout(1.8e19)
      rescue IOError => e
        e.message
      end
      sleep 0.3
      waiting = waiter.status
      waiter.raise(IOError, "stop waiting")
      states = [waiting, waiter.join(5) ? waiter.value : "the interrupt did not end the wait"]
      $stdout.binmode.write(JSON.generate(states))
      $stdout.flush
      exit!(0)
    RUBY

    assert_equal ["sleep", "stop waiting"], states
  end

  def test_a_bad_timeout_raises
    error = assert_raises(ArgumentError) { receiver.recv_timeout(-1) }
    assert_equal "cannot convert float seconds to Duration: value is negative", error.message
    assert_raises(ArgumentError) { receiver.recv_timeout(Float::NAN) }
    # From 2 ** 64 seconds on, no Duration holds the timeout, and Rust's
    # Duration::from_secs_f64 would panic (events.rs, timeout).
    error = assert_raises(ArgumentError) { receiver.recv_timeout(1e30) }
    assert_equal "cannot convert float seconds to Duration: value is either too big or NaN", error.message
    assert_raises(ArgumentError) { receiver.recv_timeout(2 ** 64) }
    assert_raises(TypeError) { receiver.recv_timeout(nil) }
    assert_raises(TypeError) { receiver.recv_timeout("1") }
  end

  private def now
    Process.clock_gettime(Process::CLOCK_MONOTONIC)
  end

  # crossbeam's recv_deadline takes an Instant (src/channel.rs:932); Ruby
  # takes the seconds on the monotonic clock, as ferro-arboard's Instant
  # parameters do (docs/contributors/design/translation.md).
  def test_recv_deadline_times_out_at_its_deadline
    started = now
    error = assert_raises(Receiver::RecvTimeoutError::Timeout) { receiver.recv_deadline(started + 0.2) }

    assert_equal "timed out waiting on receive operation", error.message
    assert_operator now - started, :>=, 0.2
  end

  # A deadline already past makes crossbeam's recv_deadline return its
  # timeout without parking (src/channel.rs:932; the list flavor checks
  # the deadline before it waits). A call that did wait would take as long
  # as a call that does, so each past deadline is timed against one that
  # waits, on the same machine at the same moment, not against a number of
  # seconds a loaded machine can exceed.
  def test_recv_deadline_with_a_deadline_already_past_does_not_wait
    waited = elapsed { assert_raises(Receiver::RecvTimeoutError::Timeout) { receiver.recv_deadline(now + 0.5) } }
    started = now

    [started - 5, 0, -1.5, started - (1/2r)].each do |past|
      took = elapsed { assert_raises(Receiver::RecvTimeoutError::Timeout) { receiver.recv_deadline(past) } }
      assert_operator took, :<, waited, "recv_deadline(#{past}) took as long as a wait of 0.5 s"
    end
  end

  private def elapsed
    started = now
    yield
    now - started
  end

  def test_a_deadline_wait_lets_other_threads_run
    count = 0
    running = true
    spinner = Thread.new { count += 1 while running }
    sleep 0.05
    before = count
    assert_raises(Receiver::RecvTimeoutError::Timeout) { receiver.recv_deadline(now + 0.5) }
    during = count - before
    running = false
    spinner.join

    assert_operator during, :>, 1000, "the spinner barely ran while recv_deadline waited"
  end

  def test_a_deadline_is_any_numeric_on_the_monotonic_clock
    started = now
    assert_raises(Receiver::RecvTimeoutError::Timeout) { receiver.recv_deadline(Rational(started) + (1/5r)) }

    assert_operator now - started, :>=, 0.2
  end

  # An Instant is a real point in time, so NaN, an infinite deadline, and
  # one past what the clock holds are refused, as ferro-arboard's wait_until
  # refuses them, with the text Rust panics with (events.rs, deadline).
  def test_a_bad_deadline_raises
    error = assert_raises(RangeError) { receiver.recv_deadline(Float::NAN) }
    assert_equal "cannot convert float seconds to Duration: value is either too big or NaN", error.message
    assert_raises(RangeError) { receiver.recv_deadline(Float::INFINITY) }
    assert_raises(RangeError) { receiver.recv_deadline(1.0e300) }
    assert_raises(TypeError) { receiver.recv_deadline(nil) }
    assert_raises(TypeError) { receiver.recv_deadline("1") }
  end

  def test_the_channel_is_empty_and_unbounded
    assert_predicate receiver, :is_empty
    refute_predicate receiver, :is_full
    assert_equal 0, receiver.len
    assert_nil receiver.capacity
  end

  # crossbeam's iter, try_iter, and a receiver's IntoIterator answer its
  # Iter, TryIter, and IntoIter, each with a Debug of its own
  # (src/channel.rs:1255-1259, :1305-1309, :1353-1357). Ruby's are
  # Enumerators of those names, and only the receiver makes one.
  def test_iterators_are_enumerators_with_crossbeams_debug
    assert_equal [], receiver.try_iter.to_a
    assert_instance_of Receiver::Iter, receiver.iter
    assert_instance_of Receiver::TryIter, receiver.try_iter
    assert_instance_of Receiver::IntoIter, receiver.each
    [receiver.iter, receiver.try_iter, receiver.each].each { |events| assert_kind_of Enumerator, events }
    assert_equal "Iter { .. }", receiver.iter.debug
    assert_equal "TryIter { .. }", receiver.try_iter.debug
    assert_equal "IntoIter { .. }", receiver.each.debug
    [Receiver::Iter, Receiver::TryIter, Receiver::IntoIter].each do |iterator|
      assert_raises(NoMethodError) { iterator.new { |events| events << 1 } }
    end
  end

  # crossbeam's Iter, TryIter, and IntoIter derive neither Copy nor Clone
  # (src/channel.rs:1241-1243, :1293-1295, :1339-1341), so no Rust caller
  # can copy one. Enumerator's dup would make a second iterator, so dup and
  # clone of each raise TypeError, as the translation table's row for a type
  # with neither has it.
  def test_an_iterator_refuses_dup_and_clone
    { "Iter" => receiver.iter, "TryIter" => receiver.try_iter, "IntoIter" => receiver.each }.each do |name, events|
      [:dup, :clone].each do |copy|
        assert_copy_refused(events, "crossbeam-channel's #{name}") { events.public_send(copy) }
      end
      [true, false].each do |freeze|
        assert_copy_refused(events, "crossbeam-channel's #{name}") { events.clone(freeze:) }
      end
    end
  end

  private def assert_copy_refused(iterator, crate_type)
    error = assert_raises(TypeError, crate_type) { yield }
    assert_equal "can't copy #{iterator.class}: #{crate_type} is not Clone", error.message
  end

  # crossbeam's IntoIterator for a receiver is its iter
  # (channel.rs:1195-1212): each yields what iter does, and without a
  # block returns iter's Enumerator.
  def test_each_is_into_iterator
    subclass = Class.new(Receiver) do
      def recv
        :event
      end
    end
    taken = []
    subclass.__send__(:new).each do |event|
      taken << event
      break if taken.size == 2
    end

    assert_equal %i[event event], taken
    assert_equal %i[event event event], subclass.__send__(:new).each.first(3)
    assert_instance_of Receiver::IntoIter, receiver.each
  end

  # crossbeam's TryIter is not fused (channel.rs:1297-1309): each next reads
  # the channel again, so a TryIter that returned None answers an event that
  # arrives later. An Enumerator's next would stay ended until rewind, so
  # TryIter overrides next and peek to read the channel afresh.
  def test_a_try_iter_that_has_ended_answers_what_arrives_after
    queue = []
    subclass = Class.new(Receiver) do
      define_method(:try_recv) { queue.empty? ? raise(Receiver::TryRecvError::Empty) : queue.shift }
    end
    events = subclass.__send__(:new).try_iter

    assert_raises(StopIteration) { events.next }
    assert_raises(StopIteration) { events.peek }
    queue << :first

    assert_equal :first, events.next
    assert_raises(StopIteration) { events.next }
    queue.push(:a, :b)

    assert_equal :a, events.peek
    assert_equal :a, events.peek
    assert_equal :a, events.next
    assert_equal :b, events.next
    assert_raises(StopIteration) { events.next }
    queue.push(:c, :d)

    assert_equal %i[c d], events.to_a
    queue << :e

    assert_equal [:e], events.each.to_a
    assert_empty events.to_a
  end

  # Enumerator#next_values and #peek_values run the generator through
  # Ruby's external iteration as next and peek do, and stay ended once it
  # raised StopIteration, so TryIter reads the channel again for them too:
  # each answers the event in an Array of one, as for a yield of one value.
  def test_next_values_reads_the_channel_again_after_an_empty_read
    queue = []
    subclass = Class.new(Receiver) do
      define_method(:try_recv) { queue.empty? ? raise(Receiver::TryRecvError::Empty) : queue.shift }
    end
    events = subclass.__send__(:new).try_iter

    assert_raises(StopIteration) { events.next_values }
    queue << :first

    assert_equal [:first], events.next_values
    assert_raises(StopIteration) { events.next_values }
    queue.push(:a, :b)

    assert_equal :a, events.peek
    assert_equal [:a], events.next_values
    assert_equal [:b], events.next_values
  end

  def test_peek_values_reads_the_channel_again_after_an_empty_read
    queue = []
    subclass = Class.new(Receiver) do
      define_method(:try_recv) { queue.empty? ? raise(Receiver::TryRecvError::Empty) : queue.shift }
    end
    events = subclass.__send__(:new).try_iter

    assert_raises(StopIteration) { events.peek_values }
    queue << :first

    assert_equal [:first], events.peek_values
    assert_equal [:first], events.peek_values
    assert_equal :first, events.next
    assert_raises(StopIteration) { events.peek_values }
    queue << :second

    assert_equal [:second], events.peek_values
    assert_equal [:second], events.next_values
  end

  def test_an_event_a_try_iter_peeked_is_not_lost_to_each_or_rewind
    queue = [:a]
    subclass = Class.new(Receiver) do
      define_method(:try_recv) { queue.empty? ? raise(Receiver::TryRecvError::Empty) : queue.shift }
    end
    events = subclass.__send__(:new).try_iter

    assert_equal :a, events.peek
    events.rewind

    assert_equal :a, events.next
  end

  def test_each_and_to_a_yield_a_peeked_event_first
    queue = [:a, :b]
    subclass = Class.new(Receiver) do
      define_method(:try_recv) { queue.empty? ? raise(Receiver::TryRecvError::Empty) : queue.shift }
    end
    events = subclass.__send__(:new).try_iter

    assert_equal :a, events.peek
    assert_equal %i[a b], events.to_a
    assert_empty events.to_a
    queue.push(:c, :d)
    assert_equal :c, events.peek
    seen = []
    events.each { |event| seen << event }

    assert_equal %i[c d], seen
    assert_raises(StopIteration) { events.next }
  end

  # A timeout is any Numeric number of seconds
  # (docs/contributors/design/translation.md: durations), a Rational
  # included.
  def test_a_rational_timeout_is_seconds
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    assert_raises(Receiver::RecvTimeoutError::Timeout) { receiver.recv_timeout(1/5r) }

    assert_operator Process.clock_gettime(Process::CLOCK_MONOTONIC) - started, :>=, 0.2
  end

  # crossbeam's Debug for a receiver (channel.rs:1189-1193); inspect stays
  # Ruby's.
  def test_debug_is_crossbeams_and_inspect_rubys
    assert_equal "Receiver { .. }", receiver.debug
    assert_match(/\A#<Ferro::GlobalHotkey::GlobalHotKeyEventReceiver:0x\h+>\z/, receiver.inspect)
    assert_equal "Receiver { .. }", receiver.dup.debug
  end

  # crossbeam's Receiver is Clone (channel.rs:1174-1187): a copy reads the
  # same channel, and here it is as frozen and shareable as the receiver.
  def test_a_cloned_receiver_reads_the_same_channel
    copy = receiver.clone

    assert_predicate copy, :frozen?
    assert Ractor.shareable?(copy)
    assert receiver.same_channel(copy)
    assert_raises(Receiver::TryRecvError::Empty) { copy.try_recv }
  end

  def test_a_duplicated_receiver_is_frozen_and_shareable
    copy = receiver.dup

    refute_same receiver, copy
    assert_predicate copy, :frozen?
    assert Ractor.shareable?(copy)
    assert receiver.same_channel(copy)
    assert_raises(Receiver::TryRecvError::Empty) { copy.try_recv }
  end

  def test_try_recv_error_predicates
    empty = assert_raises(Receiver::TryRecvError::Empty) { receiver.try_recv }

    assert_predicate empty, :is_empty
    refute_predicate empty, :is_disconnected
    disconnected = Receiver::TryRecvError.from(Receiver::RecvError.new)
    assert_predicate disconnected, :is_disconnected
    refute_predicate disconnected, :is_empty
  end

  def test_recv_timeout_error_predicates
    timeout = assert_raises(Receiver::RecvTimeoutError::Timeout) { receiver.recv_timeout(0) }

    assert_predicate timeout, :is_timeout
    refute_predicate timeout, :is_disconnected
    disconnected = Receiver::RecvTimeoutError.from(Receiver::RecvError.new)
    assert_predicate disconnected, :is_disconnected
    refute_predicate disconnected, :is_timeout
  end

  # From<RecvError> (err.rs:301-307, :338-344) makes a Disconnected with
  # the Display text of the converted value.
  def test_a_recv_error_converts_to_a_disconnected
    try = Receiver::TryRecvError.from(Receiver::RecvError.new)
    timed = Receiver::RecvTimeoutError.from(Receiver::RecvError.new)

    assert_instance_of Receiver::TryRecvError::Disconnected, try
    assert_equal "receiving on an empty and disconnected channel", try.message
    assert_instance_of Receiver::RecvTimeoutError::Disconnected, timed
    assert_equal "channel is empty and disconnected", timed.message
    assert_raises(TypeError) { Receiver::TryRecvError.from(Receiver::TryRecvError::Empty.new) }
    error = assert_raises(TypeError) { Receiver::RecvTimeoutError.from("x") }
    assert_equal "wrong argument type String (expected #{Receiver::RecvError})", error.message
  end

  # An error built with new has crossbeam's Display text (err.rs:282-333).
  def test_errors_built_with_new_have_crossbeams_text
    {
      Receiver::RecvError => "receiving on an empty and disconnected channel",
      Receiver::TryRecvError::Empty => "receiving on an empty channel",
      Receiver::TryRecvError::Disconnected => "receiving on an empty and disconnected channel",
      Receiver::RecvTimeoutError::Timeout => "timed out waiting on receive operation",
      Receiver::RecvTimeoutError::Disconnected => "channel is empty and disconnected",
    }.each do |error_class, text|
      assert_equal text, error_class.new.message
      assert_equal text, error_class.new(nil).message
      assert_equal "mine", error_class.new("mine").message
      assert_equal text, assert_raises(error_class) { raise error_class }.message
    end
  end

  # Kernel#loop rescues StopIteration; a block that raises it must
  # propagate it like any exception.
  def test_a_stop_iteration_from_an_iter_block_propagates
    subclass = Class.new(Receiver) do
      def recv
        :event
      end
    end

    error = assert_raises(StopIteration) { subclass.__send__(:new).iter.each { raise StopIteration, "consumer stopped" } }
    assert_equal "consumer stopped", error.message
  end

  def test_a_stop_iteration_from_a_try_iter_block_propagates
    subclass = Class.new(Receiver) do
      def try_recv
        :event
      end
    end

    error = assert_raises(StopIteration) { subclass.__send__(:new).try_iter.each { raise StopIteration, "consumer stopped" } }
    assert_equal "consumer stopped", error.message
  end

  def test_every_receiver_reads_the_one_channel
    one = receiver

    assert one.same_channel(receiver)
    assert one.same_channel(one.dup)
    assert_raises(TypeError) { one.same_channel(Object.new) }
    assert_predicate one, :frozen?
    assert Ractor.shareable?(one)
    assert_raises(NoMethodError) { Receiver.new }
  end
end
