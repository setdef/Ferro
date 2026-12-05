# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# The Ruby side of time's iterators (docs/contributors/design/gems/time.md,
# "Iterators"): Enumerator subclasses whose +next+ and +peek+ raise
# StopIteration while time's other steps answer +nil+, +rewind+ and +size+,
# argument types, Enumerable over a copy, the overrides' argument forms,
# copies and frozen iterators, equality and +inspect+, +all+ and +any+ with
# blocks that raise or break, and what a reversed weekday iterator cannot do.
class TestIter < Minitest::Test
  include TimeSuite

  I = Ferro::Time::Iter

  private def january(day)
    date(2019, 1, day)
  end

  private def five_days
    january(1).iter_to(january(5))
  end

  private def each_kind
    [
      five_days,
      Month.iter_from(Month::May),
      Weekday.iter_from(Weekday::Friday),
      Month.iter_from(Month::May).rev,
      Weekday.iter_from(Weekday::Friday).rev,
]
  end

  # translation.md's row for an iterator type with an inherent method or a
  # Debug of its own: a subclass of Enumerator named for the type.
  def test_each_iterator_is_an_enumerator_named_for_times_type
    [I::DateIter, I::MonthIter, I::WeekdayIter, I::Rev].each do |klass|
      assert_operator klass, :<, Enumerator
    end
    each_kind.each { |iter| assert_kind_of Enumerator, iter }
  end

  # Only next and peek raise StopIteration, as an Enumerator's do; time's
  # other steps answer nil where Rust answers None.
  def test_next_and_peek_raise_stop_iteration_and_the_other_steps_answer_nil
    iter = january(1).iter_to(january(1))
    assert_equal january(1), iter.next
    [-> { iter.next }, -> { iter.peek }, -> { iter.next_values }, -> { iter.peek_values }].each do |step|
      error = assert_raises(StopIteration, &step)
      assert_equal "iteration reached an end", error.message
    end
    assert_nil iter.next_back
    assert_nil iter.nth(0)
    assert_nil iter.nth_back(0)
    assert_equal [january(1)], january(1).iter_to(january(1)).next_values
  end

  def test_peek_answers_what_next_will_and_moves_nothing
    each_kind.each do |iter|
      before = iter.debug
      peeked = iter.peek
      assert_equal peeked, iter.peek
      assert_equal [peeked], iter.peek_values
      assert_equal before, iter.debug, "#{iter.class} peek moved the iterator"
      assert_equal peeked, iter.next
      refute_equal before, iter.debug
    end
    iter = five_days
    iter.next_back
    assert_equal january(1), iter.peek
    assert_equal 4, iter.len
  end

  # rewind returns to where the iterator stood when it was made, or when
  # dup copied it, as Enumerator#rewind returns to the start.
  def test_rewind_returns_to_where_the_iterator_was_made_or_copied
    each_kind.each do |iter|
      first = iter.next
      iter.nth(2)
      assert_same iter, iter.rewind
      assert_equal first, iter.next
      copy = iter.dup
      second = copy.next
      copy.nth(3)
      copy.rewind
      assert_equal second, copy.next, "#{iter.class} rewinds a copy to where dup made it"
    end
    iter = five_days
    iter.next_back
    iter.rewind
    assert_equal january(5), iter.next_back
  end

  # size is time's len, or infinity for a cycle, through Enumerator's own
  # size, so Enumerator's sized enumerators read it too.
  def test_size_is_len_or_infinity
    iter = five_days
    assert_equal 5, iter.size
    iter.next
    assert_equal 4, iter.size
    assert_equal 4, iter.with_index.size
    assert_equal [[january(2), 0], [january(3), 1]], iter.with_index.first(2)
    assert_equal january(2), iter.next
    [Month.iter_from(Month::May), Weekday.iter_from(Weekday::Monday).rev].each do |cycle|
      assert_equal Float::INFINITY, cycle.size
      assert_equal Float::INFINITY, cycle.with_index.size
    end
  end

  def test_arguments_are_checked_as_rusts_types_are
    error = assert_raises(TypeError) { I::DateIter.new(1, january(1)) }
    assert_equal "no implicit conversion of Integer into Ferro::Time::Date", error.message
    assert_raises(TypeError) { I::DateIter.new(january(1), nil) }
    assert_raises(TypeError) { january(1).iter_to("2019-01-05") }
    error = assert_raises(TypeError) { I::MonthIter.new(Weekday::Monday) }
    assert_equal "no implicit conversion of Ferro::Time::Weekday into Ferro::Time::Month", error.message
    assert_raises(TypeError) { Weekday.iter_from(Month::May) }
    assert_raises(RangeError) { five_days.nth(-1) }
    assert_raises(RangeError) { Month.iter_from(Month::May).nth(2 ** 64) }
  end

  def test_enumerable_walks_a_copy_from_the_current_place
    iter = five_days
    assert_equal january(1), iter.next
    assert_equal [january(2), january(3)], iter.first(2)
    assert_equal [january(2), january(3)], iter.first(2)
    assert_equal (2..5).map { |day| january(day) }, iter.to_a
    assert_equal january(2), iter.next
    assert_equal %w[2019-01-03 2019-01-04 2019-01-05], iter.map(&:to_s)
    assert_includes iter, january(4)
  end

  def test_each_returns_the_iterator_and_keeps_its_place
    iter = five_days
    seen = []
    assert_same iter, iter.each { |d| seen << d }
    assert_equal 5, seen.size
    assert_equal 5, iter.len
  end

  def test_each_without_a_block_is_an_enumerator_with_times_size
    iter = five_days
    iter.next
    enumerator = iter.each
    assert_kind_of Enumerator, enumerator
    assert_equal 4, enumerator.size
    assert_equal Float::INFINITY, Month.iter_from(Month::May).each.size
    assert_equal Float::INFINITY, Weekday.iter_from(Weekday::Friday).rev.each.size
    assert_equal [january(2), january(3)], enumerator.take(2)
  end

  def test_the_overrides_take_enumerables_arguments_too
    iter = five_days
    assert_equal 1, iter.count(january(3))
    assert_equal 2, iter.count { |d| d.day.even? }
    assert_equal [january(5), january(4)], iter.max(2)
    assert_equal [january(1), january(2)], iter.min(2)
    assert_equal january(1), iter.max { |a, b| b <=> a }
    assert_equal january(5), iter.min { |a, b| b <=> a }
    assert_equal 5, iter.len, "Enumerable's forms walk a copy and consume nothing"
    assert_equal 5, iter.count
    assert_raises(IOError) { iter.len }
    months = Month.iter_from(Month::May)
    assert_equal 1, months.each.lazy.select { |m| m == Month::June }.first(1).size
  end

  def test_an_infinite_iterator_runs_until_the_block_breaks
    seen = []
    Month.iter_from(Month::November).each do |month|
      seen << month
      break if seen.size == 3
    end
    assert_equal [Month::November, Month::December, Month::January], seen
    assert_equal [[Weekday::Sunday, Weekday::Monday]], Weekday.iter_from(Weekday::Sunday).each_slice(2).first(1)
    assert Month.iter_from(Month::May).any? { |m| m == Month::April }
  end

  def test_next_never_ends_for_the_cycles
    months = Month.iter_from(Month::December)
    assert_equal [Month::December] + Month.const_get(:ALL) + [Month::January], Array.new(14) { months.next }
    days = Weekday.iter_from(Weekday::Monday).rev
    assert_equal [Weekday::Monday, Weekday::Sunday, Weekday::Saturday], Array.new(3) { days.next }
  end

  def test_rev_starts_from_the_place_and_consumes_the_iterator
    months = Month.iter_from(Month::January)
    months.next
    rev = months.rev
    assert_equal [Month::February, Month::January, Month::December], rev.first(3)
    error = assert_raises(IOError) { months.next }
    assert_equal "Ferro::Time::Iter::MonthIter consumed by MonthIter#rev", error.message
    assert_kind_of I::Rev, Weekday.iter_from(Weekday::Monday).rev
    assert_raises(NoMethodError) { I::Rev.new }
  end

  # The iterators and the methods of time's that take the iterator by
  # value (iter/date_iter.rs:91-98, :141-154; iter/month_iter.rs:46,
  # :73-111, :136-174; iter/weekday_iter.rs:45, :72-78, :119-125): each
  # uses it up, as a Rust move does.
  private def consumers
    [
      ["DateIter", -> { five_days }, %i[count last max min is_sorted]],
      ["MonthIter", -> { Month.iter_from(Month::May) }, %i[rev max min is_sorted]],
      ["WeekdayIter", -> { Weekday.iter_from(Weekday::Monday) }, %i[rev]],
      ["Rev", -> { Month.iter_from(Month::May).rev }, %i[max min is_sorted]],
    ]
  end

  # A consumed iterator raises IOError on any later use, as a closed IO
  # does (docs/contributors/design/translation.md;
  # docs/contributors/design/gems/time.md,
  # "Methods that take the iterator by value"), naming the method that
  # consumed it.
  def test_a_method_that_takes_the_iterator_by_value_uses_it_up
    consumers.each do |type, make, methods|
      methods.each do |method|
        iter = make.call
        iter.public_send(method)
        {
          next: -> { iter.next },
          nth: -> { iter.nth(0) },
          size_hint: -> { iter.size_hint },
          debug: -> { iter.debug },
          dup: -> { iter.dup },
          clone: -> { iter.clone },
          first: -> { iter.first(1) },
          again: -> { iter.public_send(method) },
          left: -> { iter == make.call },
          right: -> { make.call == iter },
        }.each do |use, call|
          error = assert_raises(IOError, "#{type}##{method}, then #{use}", &call)
          assert_equal "Ferro::Time::Iter::#{type} consumed by #{type}##{method}", error.message
        end
      end
    end
  end

  def test_every_use_of_a_consumed_date_iter_raises
    iter = five_days
    iter.last
    [
      -> { iter.next_back },
      -> { iter.nth_back(0) },
      -> { iter.len },
      -> { iter.each { nil } },
      -> { iter.reverse_each { nil } },
      -> { iter.to_a },
      -> { iter.count(january(1)) },
    ].each { |use| assert_raises(IOError, &use) }
    assert_match(/\A#<Ferro::Time::Iter::DateIter: #<Enumerator::Generator:0x\h+>:each>\z/, iter.inspect,
      "inspect stays Enumerator's, as a closed IO's stays IO's")
    [-> { iter.peek }, -> { iter.rewind }, -> { iter.size }, -> { iter.with_index.to_a }].each do |use|
      assert_raises(IOError, &use)
    end
  end

  def test_every_use_of_a_consumed_cycle_raises
    months = Month.iter_from(Month::May)
    months.is_sorted
    assert_raises(IOError) { months.all { true } }
    assert_raises(IOError) { months.any { true } }
    assert_raises(IOError) { months.count }
    assert_raises(IOError) { months.rev }
  end

  # time panics on count and last of a cycle after the move, so the cycle
  # is used up before the refusal.
  def test_counting_a_cycle_uses_it_up_before_it_refuses
    [
      ["MonthIter", -> { Month.iter_from(Month::May) }],
      ["WeekdayIter", -> { Weekday.iter_from(Weekday::Monday) }],
      ["Rev", -> { Month.iter_from(Month::May).rev }],
      ["Rev", -> { Weekday.iter_from(Weekday::Monday).rev }],
    ].each do |type, make|
      %i[count last].each do |method|
        iter = make.call
        assert_raises(RangeError) { iter.public_send(method) }
        error = assert_raises(IOError) { iter.next }
        assert_equal "Ferro::Time::Iter::#{type} consumed by #{type}##{method}", error.message
      end
    end
  end

  # Rust moves a binding that is not mut, and Ruby closes a frozen IO, so a
  # frozen iterator is consumed like any other.
  def test_a_frozen_iterator_can_be_consumed
    iter = five_days.freeze
    assert_equal january(5), iter.max
    assert_raises(IOError) { iter.len }
    months = Month.iter_from(Month::May).freeze
    assert_equal Month::May, months.rev.next
    assert_raises(IOError) { months.size_hint }
  end

  def test_dup_and_clone_copy_the_iterator
    iter = five_days
    copy = iter.dup
    assert_equal january(1), copy.next
    assert_equal january(1), iter.next
    months = Month.iter_from(Month::May)
    assert_equal months, months.clone
    rev = months.rev
    assert_equal rev, rev.dup
    refute_same rev, rev.dup
  end

  # Enumerator's own copy keeps the original's generator, so each copy gets
  # one of its own, which walks the copy.
  def test_a_copy_walks_from_its_own_place
    each_kind.each do |iter|
      [iter.dup, iter.clone].each do |copy|
        copy.next
        assert_equal [copy.peek], copy.first(1), "#{iter.class} copy walks the copy"
        assert_equal [iter.peek], iter.first(1), "#{iter.class} original walks the original"
      end
    end
  end

  def test_a_frozen_iterator_does_not_advance
    iter = five_days.freeze
    [-> { iter.next }, -> { iter.next_back }, -> { iter.nth(1) }, -> { iter.nth_back(1) }].each do |advance|
      error = assert_raises(FrozenError, &advance)
      assert_equal "can't modify frozen Ferro::Time::Iter::DateIter: #{iter.inspect}", error.message
    end
    assert_equal 5, iter.len
    assert_equal 5, iter.to_a.size
    assert_predicate iter.clone, :frozen?
    refute_predicate iter.dup, :frozen?
    assert_equal january(1), iter.dup.next
    [Month.iter_from(Month::May), Weekday.iter_from(Weekday::Monday), Month.iter_from(Month::May).rev].each do |cycle|
      cycle.freeze
      assert_raises(FrozenError) { cycle.next }
      assert_raises(FrozenError) { cycle.nth(1) }
      assert cycle.all { true }
    end
  end

  # A frozen Enumerator raises FrozenError from next, peek, and rewind, and
  # so does a frozen iterator, though peek and rewind change nothing time
  # can see.
  def test_a_frozen_iterator_does_not_peek_or_rewind
    each_kind.each do |iter|
      iter.freeze
      %i[peek peek_values next_values rewind].each do |method|
        error = assert_raises(FrozenError, "#{iter.class}##{method}") { iter.public_send(method) }
        assert_same iter, error.receiver
      end
      assert_equal 1, iter.first(1).size, "#{iter.class} walks a copy"
    end
  end

  def test_initialize_copy_and_initialize_refuse_a_frozen_iterator
    frozen = five_days.freeze
    assert_raises(FrozenError) { frozen.__send__(:initialize_copy, five_days) }
    assert_raises(FrozenError) { frozen.__send__(:initialize, january(1), january(2)) }
    frozen_months = Month.iter_from(Month::May).freeze
    assert_raises(FrozenError) { frozen_months.__send__(:initialize, Month::June) }
    assert_raises(FrozenError) { Month.iter_from(Month::May).rev.freeze.__send__(:initialize_copy, Month.iter_from(Month::May).rev) }
  end

  # allocate makes an Enumerator that nothing initialized, whose methods
  # raise as Enumerator's own do for one.
  def test_allocate_makes_an_uninitialized_enumerator
    [I::DateIter, I::MonthIter, I::WeekdayIter].each do |klass|
      iter = klass.allocate
      [-> { iter.next }, -> { iter.debug }, -> { iter.size }, -> { iter.to_a }, -> { iter == iter }].each do |use|
        error = assert_raises(ArgumentError, klass.name, &use)
        assert_equal "uninitialized enumerator", error.message
      end
    end
    assert_raises(NoMethodError) { I::Rev.allocate }
    assert_raises(NoMethodError) { Month.iter_from(Month::May).rev.class.allocate }
  end

  def test_equality_is_times_derived_partial_eq
    assert_equal five_days, five_days
    advanced = five_days
    advanced.next
    refute_equal five_days, advanced
    refute five_days.eql?(five_days)
    refute_equal five_days, five_days.to_a
    refute_equal Month.iter_from(Month::May), Month.iter_from(Month::June)
    refute_equal Month.iter_from(Month::May).rev, Weekday.iter_from(Weekday::Monday).rev
    refute_equal Month.iter_from(Month::May), Month.iter_from(Month::May).rev
  end

  def test_debug_is_times_debug
    iter = five_days
    assert_equal january(5), iter.nth(4)
    # time leaves the front where it was when nth takes the last date.
    assert_equal "DateIter { front: 2019-01-01, back: None }", iter.debug
    assert_equal "Rev { iter: WeekdayIter { current: Sunday } }", Weekday.iter_from(Weekday::Sunday).rev.debug
    assert_match(/\A#<Ferro::Time::Iter::DateIter: #<Enumerator::Generator:0x\h+>:each>\z/, iter.inspect)
  end

  def test_all_and_any_test_each_item_once_from_the_first_and_leave_the_iterator_alone
    months = Month.iter_from(Month::May)
    seen = []
    assert(months.all { |m| seen << m })
    assert_equal Month.const_get(:ALL), seen
    assert_equal Month::May, months.next
    days = []
    refute(Weekday.iter_from(Weekday::Friday).rev.any { |d| (days << d) && false })
    assert_equal Weekday.const_get(:ALL), days
  end

  def test_all_and_any_pass_on_a_raise_or_a_break
    months = Month.iter_from(Month::May)
    error = assert_raises(ZeroDivisionError) { months.all { 1 / 0 } }
    assert_equal "divided by 0", error.message
    assert_equal :done, months.any { break :done }
    count = 0
    assert_equal 3, Weekday.iter_from(Weekday::Monday).all { ((count += 1) == 3) ? (break count) : true }
    assert_equal Month::May, months.next
  end

  # Rust's all and any take a closure, which the translation table's
  # closure row makes a callable or a block in its place
  # (docs/contributors/design/translation.md).
  def test_all_and_any_take_a_callable_or_a_block_and_not_both
    cycles = [
      Month.iter_from(Month::May),
      Weekday.iter_from(Weekday::Monday),
      Month.iter_from(Month::May).rev,
      Weekday.iter_from(Weekday::Monday).rev,
    ]
    cycles.each do |cycle|
      name = cycle.class.name
      assert cycle.all(-> (_) { true }), name
      refute cycle.any(proc { false }), name
      %i[all any].each do |method|
        error = assert_raises(ArgumentError, name) { cycle.public_send(method, -> (_) { true }) { true } }
        assert_equal "give f or a block, not both", error.message
        error = assert_raises(ArgumentError, name) { cycle.public_send(method) }
        assert_equal "give f or a block", error.message
        error = assert_raises(TypeError, name) { cycle.public_send(method, :odd?) }
        assert_equal "wrong argument type Symbol (expected a callable)", error.message
      end
    end
  end

  def test_a_raise_or_a_break_stops_times_loop_at_once
    iterators = [
      Month.iter_from(Month::May),
      Weekday.iter_from(Weekday::Monday),
      Month.iter_from(Month::May).rev,
      Weekday.iter_from(Weekday::Monday).rev,
]
    iterators.product(%i[all any]).each do |iter, method|
      calls = 0
      assert_raises(ArgumentError) do
        iter.public_send(method) do
          calls += 1
          raise ArgumentError
        end
      end
      assert_equal 1, calls, "#{iter.inspect} #{method} after a raise"
      calls = 0
      result = iter.public_send(method) do
        calls += 1
        break :out
      end
      assert_equal :out, result
      assert_equal 1, calls, "#{iter.inspect} #{method} after a break"
    end
  end

  def test_all_and_any_keep_their_items_through_a_collection
    GC.stress = true
    answer = Month.iter_from(Month::May).rev.all { |m| m.to_s.dup.length.positive? }
  ensure
    GC.stress = false
    assert answer
  end

  def test_a_reversed_weekday_iterator_lacks_what_weekdays_lack
    rev = Weekday.iter_from(Weekday::Monday).rev
    forward = Weekday.iter_from(Weekday::Monday)
    expected = assert_raises(ArgumentError) { forward.max }
    assert_equal expected.message, assert_raises(ArgumentError) { rev.max }.message
    assert_equal expected.message, assert_raises(ArgumentError) { rev.min }.message
    refute_respond_to forward, :is_sorted
    refute_respond_to rev, :is_sorted
    assert_raises(NoMethodError) { rev.__send__(:is_sorted) }
    months = -> { Month.iter_from(Month::May).rev }
    assert_respond_to months.call, :is_sorted
    refute months.call.is_sorted
    assert_equal Month::December, months.call.max
    assert_equal Month::January, months.call.min
  end

  def test_both_kinds_of_rev_are_revs_and_copy_as_their_kind
    months = Month.iter_from(Month::May).rev
    days = Weekday.iter_from(Weekday::Monday).rev
    [months, days].each do |rev|
      assert_kind_of I::Rev, rev
      assert_instance_of rev.class, rev.dup
      assert_equal rev, rev.clone
    end
    refute_equal months.class, days.class
    assert_equal Weekday::Monday, days.dup.next
    error = assert_raises(TypeError) { days.dup.__send__(:initialize_copy, months) }
    assert_equal "initialize_copy should take same class object", error.message
  end

  def test_a_blocks_stop_iteration_leaves_an_infinite_each
    [
      Month.iter_from(Month::May),
      Weekday.iter_from(Weekday::Monday),
      Month.iter_from(Month::May).rev,
      Weekday.iter_from(Weekday::Monday).rev,
].each do |iter|
      calls = 0
      assert_raises(StopIteration, iter.inspect) do
        iter.each do
          calls += 1
          raise StopIteration
        end
      end
      assert_equal 1, calls
    end
  end

  def test_date_iter_reverse_each_walks_back_from_a_copy
    iter = five_days
    iter.next
    assert_equal (2..5).map { |day| january(day) }.reverse, iter.reverse_each.to_a
    assert_equal 4, iter.reverse_each.size
    seen = []
    assert_same iter, iter.reverse_each { |d| seen << d }
    assert_equal 4, seen.size
    assert_equal january(2), iter.next
    assert_equal [T::Date::MAX, T::Date::MAX.previous_day], january(1).iter_to(T::Date::MAX).reverse_each.first(2)
  end

  def test_max_and_min_of_nil_are_times
    assert_equal Month::December, Month.iter_from(Month::May).max(nil)
    assert_equal Month::January, Month.iter_from(Month::May).min(nil)
    assert_equal Month::December, Month.iter_from(Month::May).rev.max(nil)
    assert_equal january(5), five_days.max(nil)
    assert_equal january(1), five_days.min(nil)
  end

  # Ruby 4.1 copies an iterator for another Ractor through its Marshal
  # hooks, _dump_data on the original and _load_data on an object it
  # allocates (docs/contributors/design/gems/time.md,
  # "Copies between Ractors"). Ruby 4.0 copies no Enumerator to another
  # Ractor and never calls them, so they are driven here as Ruby 4.1 drives
  # them, on every Ruby; test_ractor.rb sends the iterators themselves.
  def test_the_ractor_copy_hooks_copy_an_iterator_where_it_stands
    each_kind.each do |iter|
      iter.next
      snapshot = iter.__send__(:_dump_data)
      assert Ractor.shareable?(snapshot), iter.debug
      copy = Class.instance_method(:allocate).bind_call(iter.class)
      copy.__send__(:_load_data, snapshot)
      assert_equal iter, copy
      assert_equal iter.debug, copy.debug
      assert_equal iter.first(2), copy.first(2), "the copy walks"
      copy.next
      refute_equal iter, copy, "the copy advances apart"
      copy.rewind
      assert_equal iter, copy, "the copy rewinds to where it was copied"
      assert_equal iter.next, copy.next
    end
  end

  def test_the_ractor_copy_hooks_refuse_what_dup_refuses
    months = Month.iter_from(Month::May)
    snapshot = months.__send__(:_dump_data)
    reversed = Weekday.iter_from(Weekday::Friday).rev
    error = assert_raises(TypeError) { reversed.__send__(:_load_data, snapshot) }
    assert_equal "a snapshot of Ferro::Time::Iter::MonthIter cannot load into Ferro::Time::Iter::Rev::Weekdays",
      error.message
    error = assert_raises(TypeError) do
      reversed.__send__(:_load_data, Month.iter_from(Month::May).rev.__send__(:_dump_data))
    end
    assert_equal "a snapshot of Ferro::Time::Iter::Rev::Months cannot load into Ferro::Time::Iter::Rev::Weekdays",
      error.message
    assert_equal "Rev { iter: WeekdayIter { current: Friday } }", reversed.debug
    assert_raises(TypeError) { months.__send__(:_load_data, "May") }
    frozen = Month.iter_from(Month::June).freeze
    assert_raises(FrozenError) { frozen.__send__(:_load_data, snapshot) }
    months.rev
    error = assert_raises(IOError) { months.__send__(:_dump_data) }
    assert_equal "Ferro::Time::Iter::MonthIter consumed by MonthIter#rev", error.message
  end

  # The hooks are Marshal's too, and Marshal refuses an iterator in the
  # words it used before they existed: time gives these values no format.
  def test_marshal_refuses_an_iterator
    each_kind.each do |iter|
      error = assert_raises(TypeError) { Marshal.dump(iter) }
      assert_equal "no _dump_data is defined for class #{iter.class}", error.message
    end
    snapshot_class = T.const_get(:Native)::Snapshot
    assert_raises(TypeError) { snapshot_class.allocate }
  end

  def test_iterators_stay_in_their_ractor
    [five_days, Month.iter_from(Month::May), Weekday.iter_from(Weekday::Monday), Month.iter_from(Month::May).rev]
      .each do |iter|
        refute Ractor.shareable?(iter.freeze)
        assert_raises(Ractor::Error) { Ractor.make_shareable(iter) }
      end
  end
end
