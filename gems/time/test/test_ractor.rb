# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# time's types are plain Copy data and the extension keeps no Ruby value
# in a static, so the extension is marked Ractor-safe and every value the
# gem makes is frozen and shareable (gems/time/docs/contributors/design.md,
# "The GVL and Ractors"). Without rb_ext_ractor_safe, every native call from a
# non-main Ractor raises Ractor::UnsafeError.
#
# On Windows the script runs in a child process, because of the Ruby 4.0
# barrier bug that gems/arboard/docs/contributors/design.md describes ("Ruby
# 4.0's Ractor barrier on Windows"). Elsewhere it runs in this process.
class TestRactor < Minitest::Test
  include TimeSuite

  private def run_script(script)
    return in_child(script) if Gem.win_platform?

    experimental = Warning[:experimental]
    Warning[:experimental] = false
    # A fresh binding each time, so one script's locals are not another's
    # outer variables, which a Ractor's block may not touch.
    JSON.parse(JSON.generate(eval(script, Object.new.instance_eval { binding })))
  ensure
    Warning[:experimental] = experimental unless Gem.win_platform?
  end

  def test_another_ractor_parses_formats_and_does_arithmetic
    result = run_script(<<~RUBY)
      Ractor.new do
        t = Ferro::Time
        iso = t::FormatDescription::WellKnown::Iso8601
        at = t::OffsetDateTime.parse("2026-10-26T12:00:00.000Z", iso::DEFAULT)
        later = at + t::Duration.days(1)
        [later.format(iso::DATE), later.weekday.to_s, t::UtcOffset.current_local_offset.is_a?(t::UtcOffset)]
      end.value
    RUBY

    assert_equal ["2026-10-27", "Tuesday", true], result
  end

  def test_every_value_is_shareable
    result = run_script(<<~RUBY)
      t = Ferro::Time
      values = [
        t::Date::MIN, t::Time::MIDNIGHT, t::PlainDateTime::MAX, t::UtcDateTime::UNIX_EPOCH,
        t::OffsetDateTime::UNIX_EPOCH, t::UtcOffset::UTC, t::Duration::DAY, t::Month::May, t::Weekday::Friday,
        t::FormatDescription.parse_owned(3, "[year]"), t::FormatDescription::WellKnown::Iso8601::DEFAULT,
        t::Timestamp::MAX,
      ]
      shareable = values.map { |value| Ractor.shareable?(value) }
      Ractor.new(values) do |shared|
        refused = begin
          shared[1].format(shared[10])
        rescue TypeError => e
          e.message
        end
        [shared[0].to_s, shared[6].to_s, shared[4].format(shared[9]), refused, (shared[11] - shared[11]).to_s]
      end.value => answers
      [shareable, answers]
    RUBY

    assert_equal [true] * 12, result.first
    assert_equal [
      LARGE_DATES ? "-999999-01-01" : "-9999-01-01",
      "1d",
      "1970",
      "this Iso8601 configuration formats date components, but this type cannot provide them",
      "0s",
], result.last
  end

  # The iterators and units work in another Ractor: the iterators made
  # there, since they are not shareable (gems/time/docs/contributors/design.md,
  # "Copies between Ractors"), and the units shared, since they are frozen.
  def test_another_ractor_iterates_and_converts_units
    result = run_script(<<~RUBY)
      Ractor.new(Ferro::Time::Unit::Second) do |second|
        t = Ferro::Time
        start = t::Date.from_calendar_date(2019, t::Month::December, 30)
        dates = start.iter_to(start.next_day.next_day).map(&:to_s)
        months = t::Month.iter_from(t::Month::May)
        [dates, t::Month.iter_from(t::Month::May).rev.first(2).map(&:to_s), months.any { |m| m == t::Month::June },
          t::Unit::Nanosecond.per(second), second < t::Unit::Unit::Minute,]
      end.value
    RUBY

    assert_equal [%w[2019-12-30 2019-12-31 2020-01-01], %w[May April], true, 1_000_000_000, true], result
  end

  # Ruby's words for refusing to move an object of +klass+, which Ruby 4.1
  # rewords.
  private def move_refusal(klass)
    if Gem::Version.new(RUBY_VERSION) >= Gem::Version.new("4.1")
      "can not move a #{klass} object"
    else
      "can not move #{klass} object."
    end
  end

  private def ruby41?
    Gem::Version.new(RUBY_VERSION) >= Gem::Version.new("4.1")
  end

  # A mutable iterator never crosses Ractors itself: moving one is refused.
  # On Ruby 4.1, passing one to Ractor.new hands the other Ractor its own
  # copy, made with the Marshal hooks _dump_data and _load_data, which
  # advances apart from the original. Ruby 4.0 copies no Enumerator to
  # another Ractor, and refuses each iterator
  # (gems/time/docs/contributors/design.md, "Copies between Ractors").
  def test_an_iterator_reaches_another_ractor_only_as_a_copy
    result = run_script(<<~RUBY)
      t = Ferro::Time
      start = t::Date.from_calendar_date(2019, t::Month::January, 1)
      iters = [
        start.iter_to(start.next_day.next_day), t::Month.iter_from(t::Month::May),
        t::Weekday.iter_from(t::Weekday::Friday), t::Month.iter_from(t::Month::May).rev,
        t::Weekday.iter_from(t::Weekday::Friday).rev,
      ]
      copied = iters.map do |iter|
        Ractor.new(iter) { |copy| [copy.class.name, copy.next.to_s, copy.next.to_s] }.value
      rescue Ractor::Error => e
        e.message
      end
      originals = iters.map { |iter| iter.next.to_s }
      receiver = Ractor.new { Ractor.receive }
      moved = begin
        receiver.send(iters[1], move: true)
        :moved
      rescue Ractor::Error => e
        e.message
      ensure
        receiver.send(nil)
      end
      [copied, originals, moved]
    RUBY

    copies = [
      ["Ferro::Time::Iter::DateIter", "2019-01-01", "2019-01-02"],
      %w[Ferro::Time::Iter::MonthIter May June],
      %w[Ferro::Time::Iter::WeekdayIter Friday Saturday],
      %w[Ferro::Time::Iter::Rev::Months May April],
      %w[Ferro::Time::Iter::Rev::Weekdays Friday Thursday],
]
    refusals = copies.map { |(name, *)| "can not copy #{name} object." }
    assert_equal ruby41? ? copies : refusals, result[0]
    assert_equal %w[2019-01-01 May Friday May Friday], result[1]
    # Ruby 4.0 reaches the iterator's native object, its instance variable,
    # before the iterator, and names that object's class.
    assert_equal move_refusal(ruby41? ? "Ferro::Time::Iter::MonthIter" : "Ferro::Time::Native::MonthIter"), result[2]
  end

  # A Parsed crosses as a copy too, on every Ruby, and on Ruby 4.1 a frozen
  # iterator arrives frozen. One that a method used up cannot be copied, as
  # dup refuses it, on either Ruby.
  def test_parsed_and_frozen_values_reach_another_ractor_as_copies
    result = run_script(<<~RUBY)
      t = Ferro::Time
      parsed = t::Parsing::Parsed.new.with_year(2019)
      copied = Ractor.new(parsed) do |copy|
        copy.set_year(2020)
        copy.year
      end.value
      frozen = t::Month.iter_from(t::Month::May).freeze
      frozen_copied = begin
        Ractor.new(frozen) { |copy| [copy.frozen?, Ractor.shareable?(copy), copy.first(1).map(&:to_s)] }.value
      rescue Ractor::Error => e
        e.message
      end
      used = t::Month.iter_from(t::Month::May)
      used.rev
      refused = begin
        Ractor.new(used) { |copy| copy }.value
        :copied
      rescue IOError => e
        e.message
      end
      [copied, parsed.year, frozen_copied, refused]
    RUBY

    frozen = ruby41? ? [true, false, ["May"]] : "can not copy Ferro::Time::Iter::MonthIter object."
    assert_equal [2020, 2019, frozen, "Ferro::Time::Iter::MonthIter consumed by MonthIter#rev"], result
  end

  # Building an error's arguments must not touch Ruby's global state:
  # registering them with the collector (BoxValue) edits a VM-wide list
  # without a lock on Ruby 4.0.9 and crashed parallel Ractors. The child
  # segfaults if that comes back.
  def test_many_ractors_raise_errors_at_once
    counts = in_child(<<~RUBY)
      t = Ferro::Time
      ractors = 8.times.map do
        Ractor.new do
          raised = 0
          20_000.times do
            Ferro::Time::Timestamp.from_seconds(2**62)
          rescue Ferro::Time::Error::ComponentRange => e
            raised += 1 if e.name == "seconds"
          end
          raised
        end
      end
      ractors.map(&:value)
    RUBY

    assert_equal [20_000] * 8, counts
  end
end
