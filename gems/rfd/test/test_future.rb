# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"
require "blocking_source"

# Future#value waits for rfd's future with the GVL released and an unblocking
# function (gems/rfd/docs/contributors/design.md, "Futures"). A BlockingSource
# makes a future that finishes only when the test says: a FIFO on Unix, whose
# open blocks until a writer comes, and a named pipe on Windows, whose read
# blocks until its server writes.
class TestFuture < Minitest::Test
  include RfdSuite

  def setup
    @dir = Dir.mktmpdir("ferro-rfd")
    @source = BlockingSource.for(PLATFORM, @dir)
  end

  def teardown
    @source&.close
    FileUtils.remove_entry(@dir) if @dir
  end

  # The native future's method that #value waits in.
  private def native_wait
    :native_value
  end

  private def read_source
    Ferro::Rfd::FileHandle.from(@source.path).read
  end

  # The writer runs only if the waiting thread released the GVL; with it
  # held, the wait never ends and the watchdog fails the test.
  def test_value_lets_other_threads_run_while_it_waits
    future = read_source
    writer = Thread.new { @source.release("from another thread") }

    assert_equal "from another thread", future.value
    writer.join
  end

  # An interrupt ends the wait without ending rfd's future; the next value
  # waits on and finishes.
  def test_an_interrupted_wait_leaves_the_future_pending
    future = read_source
    waiter = Thread.new { future.value }
    waiter.report_on_exception = false
    Thread.pass until waiter.status == "sleep"
    waiter.raise(Interrupt)

    assert_raises(Interrupt) { waiter.join }
    writer = Thread.new { @source.release("later") }

    assert_equal "later", future.value
    writer.join
  end

  def test_thread_kill_ends_a_wait_and_leaves_the_future_pending
    future = read_source
    waiter = Thread.new { future.value }
    Thread.pass until waiter.status == "sleep"
    waiter.kill
    waiter.join

    assert_equal false, waiter.status
    writer = Thread.new { @source.release("after the kill") }

    assert_equal "after the kill", future.value
    writer.join
  end

  # A wait begun with an interrupt pending that Ruby will not run yet
  # still waits with the GVL released (RfdSuite::WHILE_RAISING). The
  # writer writes only once the reader sleeps in that wait, and the value
  # is the writer's, so the writer ran during it; a wait that held the GVL
  # would never end, and the child would be killed.
  def test_a_wait_begun_while_raising_with_an_interrupt_pending_releases_the_gvl
    value, = in_child(<<~RUBY)
      #{WHILE_RAISING}
      require #{File.expand_path('blocking_source', __dir__).dump}
      Dir.mkdir(#{File.join(@dir, 'child').dump})
      source = BlockingSource.for(#{PLATFORM.inspect}, #{File.join(@dir, 'child').dump})
      reader = Thread.current
      writer = Thread.new do
        Thread.pass until reader.status == "sleep"
        source.release("written meanwhile")
      end
      future = Ferro::Rfd::FileHandle.from(source.path).read
      value = WhileRaising.run { Thread.current.wakeup; future.value }
      writer.join
      value
    RUBY

    assert_equal "written meanwhile", value
  end

  # An interrupt that raises after rfd's future finished keeps the answer
  # for the next value. Under :on_blocking, Ruby 4.0 defers the pending
  # Interrupt past the check before the wait (thread.c:319-343 at v4.0.9)
  # and raises it at the check after (thread.c:1636-1638), once the read
  # has finished. A Future that dropped the answer there and polled the
  # finished future again would panic into a lasting Ferro::Rfd::Error.
  # Ruby 4.1.0 raises it at the check before the wait instead
  # (ruby/ruby@ffff57f8ad), so there the writer writes during the next
  # value's wait.
  def test_an_interrupt_pending_under_on_blocking_keeps_the_answer
    future = read_source
    reader = Thread.current
    writer = Thread.new do
      Thread.pass until reader.status == "sleep"
      @source.release("kept")
    end

    assert_raises(Interrupt) do
      Thread.handle_interrupt(Object => :on_blocking) do
        Thread.current.raise(Interrupt)
        future.value
      end
    end
    assert_equal "kept", future.value
    writer.join
  ensure
    writer&.kill
  end

  # Ruby also checks for interrupts as a C method returns, which can
  # discard the native layer's answer before Future keeps it. A TracePoint
  # raising at that return stands in for the interrupt; a Future that
  # lost the answer there would answer the next value with "this future has already finished".
  def test_an_exception_raised_as_the_native_answer_returns_keeps_the_answer
    path = File.join(@dir, "file")
    File.write(path, "kept")
    future = Ferro::Rfd::FileHandle.from(path).read
    raised = false
    trace = TracePoint.new(:c_return) do |point|
      next if raised || point.method_id != native_wait

      raised = true
      raise Interrupt
    end

    assert_raises(Interrupt) { trace.enable { future.value } }
    assert raised
    assert_equal "kept", future.value
  end

  # .await takes the future, so the answer comes once; a later value
  # raises IOError, as a closed IO does
  # (docs/contributors/design/translation.md).
  def test_value_uses_the_future_up
    future = read_source
    writer = Thread.new { @source.release("once") }

    assert_equal "once", future.value
    writer.join
    error = assert_raises(IOError) { future.value }
    assert_equal "Ferro::Rfd::Future consumed by Future#value", error.message
  end

  # A frozen, shareable value is not consumed (the consumed-value row of
  # docs/contributors/design/translation.md): a frozen Future cannot record
  # that it was used up, so each value answers what rfd's future finished
  # with, as the native future keeps it.
  def test_a_frozen_future_answers_its_value_at_each_call
    path = File.join(@dir, "file")
    File.write(path, "again")
    future = Ferro::Rfd::FileHandle.from(path).read.freeze

    assert_equal "again", future.value
    assert_equal "again", future.value
  end

  def test_a_frozen_future_waits_for_a_pending_answer
    future = read_source.freeze
    writer = Thread.new { @source.release("late") }

    assert_equal "late", future.value
    writer.join
    assert_equal "late", future.value
  end

  def test_a_frozen_future_raises_what_the_work_raised_at_each_call
    future = Ferro::Rfd::FileHandle.from(File.join(@dir, "missing", "file")).write("x").freeze

    # Windows' codes are not errno values, so the write raises IOError there
    # (ext/ferro_rfd_dylib/src/future.rs, io_error).
    raised = (PLATFORM == :windows) ? IOError : SystemCallError
    2.times { assert_raises(raised) { future.value } }
  end

  # A frozen Future holds no Ruby lock, so its waiters wait together in the
  # native layer, as the error rule in docs/contributors/design/translation.md
  # has a second thread wait rather than be refused, and each gets what the
  # work finished with. A waiter that raised would end before it slept.
  def test_a_second_waiter_on_a_frozen_future_waits_for_the_same_answer
    future = read_source.freeze
    first = Thread.new { future.value }
    Thread.pass until first.status == "sleep"
    second = Thread.new { future.value }
    second.report_on_exception = false
    Thread.pass while second.status == "run"

    assert_equal "sleep", second.status
    @source.release("both")
    assert_equal "both", first.value
    assert_equal "both", second.value
  end

  # rfd's future wakes only the waker of its latest poll, here the second
  # waiter's. An interrupt ends that waiter, and the first still gets the
  # answer, so the wake reaches every thread still waiting.
  def test_an_interrupted_waiter_of_a_frozen_future_leaves_the_others_waiting
    future = read_source.freeze
    first = Thread.new { future.value }
    Thread.pass until first.status == "sleep"
    second = Thread.new { future.value }
    second.report_on_exception = false
    Thread.pass while second.status == "run"
    second.raise(Interrupt)

    assert_raises(Interrupt) { second.join }
    @source.release("still waited for")
    assert_equal "still waited for", first.value
  end

  # A Future used up before it was frozen stays used up.
  def test_a_future_used_up_before_it_was_frozen_stays_used_up
    path = File.join(@dir, "file")
    File.write(path, "once")
    future = Ferro::Rfd::FileHandle.from(path).read

    assert_equal "once", future.value
    assert_raises(IOError) { future.freeze.value }
  end

  def test_a_future_made_shareable_answers_its_value_at_each_call
    path = File.join(@dir, "file")
    File.write(path, "shared")
    future = Ractor.make_shareable(Ferro::Rfd::FileHandle.from(path).read)

    assert Ractor.shareable?(future)
    assert_equal "shared", future.value
    assert_equal "shared", future.value
  end

  # A second thread waiting on the same Future gets the IOError once the
  # first has the answer.
  def test_a_second_waiter_finds_the_future_used_up
    future = read_source
    first = Thread.new { future.value }
    Thread.pass until first.status == "sleep"
    second = Thread.new { future.value }
    second.report_on_exception = false
    Thread.pass until second.status == "sleep"
    @source.release("first")

    assert_equal "first", first.value
    assert_raises(IOError) { second.join }
  end

  # The native layer makes a second waiter wait, whatever the Ruby Future
  # does: a native wait beside another gets the same outcome. Only a
  # __send__ past the Ruby Future's lock reaches it.
  def test_a_second_native_wait_waits_for_the_same_outcome
    future = read_source
    first = Thread.new { future.value }
    Thread.pass until first.status == "sleep"
    second = Thread.new { future.instance_variable_get(:@native).__send__(:native_value) }
    second.report_on_exception = false
    Thread.pass while second.status == "run"

    assert_equal "sleep", second.status
    @source.release("done")
    assert_equal "done", first.value
    assert_equal [:bytes, "done"], second.value
  end

  # A Rust future is not Clone: a copy sharing the native future would
  # answer again after the original had.
  def test_a_future_cannot_be_copied
    future = read_source

    %i[dup clone].each do |copy|
      error = assert_raises(TypeError, copy.to_s) { future.public_send(copy) }
      assert_equal "allocator undefined for Ferro::Rfd::Future", error.message
    end
    writer = Thread.new { @source.release("done") }

    assert_equal "done", future.value
    writer.join
  end

  def test_a_future_is_made_only_by_rfds_methods
    assert_raises(NoMethodError) { Ferro::Rfd::Future.new(nil) }
  end
end
