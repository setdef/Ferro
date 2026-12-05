# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "stringio"
require "tempfile"
require "test_helper"

# `format_into` on every type that formats: what time wrote reaches the
# sink as the bytes it wrote (gems/time/docs/contributors/design.md,
# "Formatting and parsing"), whatever text the sink already holds, and a
# sink that is not a String is any object that answers `write`, which gets
# a call for each `write_all` time makes, and whose exception is time's
# `io::Error` (`Error::Format::StdIo`).
class TestFormatInto < Minitest::Test
  include TimeSuite

  O = Ferro::Time::FormatDescription::OwnedFormatItem

  # One value of each type that has `format_into`.
  VALUES = [
    T::Date::MIN,
    T::Time::MIDNIGHT,
    T::UtcOffset::UTC,
    T::PlainDateTime::MIN,
    T::UtcDateTime::UNIX_EPOCH,
    T::Timestamp::UNIX_EPOCH,
    T::OffsetDateTime::UNIX_EPOCH,
  ].freeze

  # time deprecated a Literal of bytes that are not ASCII in 0.3.48 but
  # still writes them as they are. "é" in UTF-8 is these two bytes.
  private def non_ascii
    quietly { O::Literal.new("\xC3\xA9".b) }
  end

  def test_bytes_that_are_not_ascii_follow_text_that_is_not_ascii
    VALUES.each do |value|
      sink = +"日本"
      count = quietly { value.format_into(sink, non_ascii) }
      assert_equal 2, count, value.class.name
      assert_equal "日本é", sink, value.class.name
      assert_equal Encoding::UTF_8, sink.encoding, value.class.name
      assert_predicate sink, :valid_encoding?, value.class.name
    end
  end

  def test_an_empty_sink_keeps_its_encoding
    VALUES.each do |value|
      sink = +""
      quietly { value.format_into(sink, non_ascii) }
      assert_equal Encoding::UTF_8, sink.encoding, value.class.name
      assert_equal "é", sink, value.class.name
    end
  end

  def test_a_sink_of_another_encoding_keeps_its_encoding_and_gets_the_bytes
    sink = (+"caf\xE9").force_encoding(Encoding::ISO_8859_1)
    quietly { T::Date::MIN.format_into(sink, non_ascii) }
    assert_equal Encoding::ISO_8859_1, sink.encoding
    assert_equal "caf\xE9\xC3\xA9".b, sink.b
  end

  def test_a_binary_sink_stays_binary
    sink = +"\xFF".b
    quietly { T::Date::MIN.format_into(sink, non_ascii) }
    assert_equal Encoding::BINARY, sink.encoding
    assert_equal "\xFF\xC3\xA9".b, sink.b
  end

  def test_text_that_is_ascii_follows_text_that_is_not_ascii
    sink = +"日本"
    assert_equal 4, date(2026, 3, 7).format_into(sink, T::FormatDescription.parse_owned(3, "[year]"))
    assert_equal "日本2026", sink
    assert_equal Encoding::UTF_8, sink.encoding
  end

  # An object that answers `write` and keeps each piece it is given, and
  # fails the call that is `fail_on`th, when it is told to.
  class Recorder
    attr_reader :pieces, :calls

    def initialize(fail_on: nil, error: nil)
      @pieces = []
      @calls = 0
      @fail_on = fail_on
      @error = error
    end

    def write(piece)
      @calls += 1
      raise @error if @calls == @fail_on

      @pieces << piece
      piece.bytesize
    end
  end

  StdIo = T::Error::Format::StdIo

  YEAR_MONTH = T::FormatDescription.parse_owned(3, "[year]-[month]")

  def test_every_type_writes_to_an_object_that_answers_write
    VALUES.each do |value|
      sink = Recorder.new
      count = quietly { value.format_into(sink, non_ascii) }
      assert_equal 2, count, value.class.name
      assert_equal ["\xC3\xA9".b], sink.pieces, value.class.name
    end
  end

  def test_the_sink_gets_a_binary_string_for_each_write_time_makes
    sink = Recorder.new
    assert_equal 7, date(2026, 3, 7).format_into(sink, YEAR_MONTH)
    assert_equal "2026-03", sink.pieces.join
    assert_operator sink.pieces.size, :>, 2
    assert_includes sink.pieces, "-"
    sink.pieces.each { |piece| assert_equal Encoding::BINARY, piece.encoding }
    assert_equal sink.pieces, sink.pieces.reject(&:empty?)
  end

  def test_the_pieces_of_iso_8601_are_times
    sink = Recorder.new
    T::OffsetDateTime::UNIX_EPOCH.format_into(sink, Iso8601::DEFAULT)
    assert_equal "1970-01-01T00:00:00.000000000Z", sink.pieces.join
    assert_equal ["T", "Z"], sink.pieces.select { |piece| %w[T Z].include?(piece) }
  end

  def test_a_string_io_takes_the_bytes
    sink = StringIO.new
    assert_equal 7, date(2026, 3, 7).format_into(sink, YEAR_MONTH)
    assert_equal "2026-03", sink.string
  end

  def test_an_io_takes_the_bytes
    Tempfile.create("format_into") do |file|
      assert_equal 7, date(2026, 3, 7).format_into(file, YEAR_MONTH)
      file.flush
      assert_equal "2026-03", File.read(file.path)
    end
  end

  def test_an_object_that_does_not_answer_write_is_refused_before_formatting
    [nil, 1, :text, Object.new, [], "x".method(:+)].each do |sink|
      error = assert_raises(TypeError, sink.inspect) { date(2026, 3, 7).format_into(sink, YEAR_MONTH) }
      assert_equal "wrong argument type #{sink.class} (expected String or an object that answers write)", error.message
    end
  end

  def test_an_exception_the_sink_raises_is_a_std_io_error_that_holds_it
    failure = IOError.new("closed stream")
    sink = Recorder.new(fail_on: 2, error: failure)
    error = assert_raises(StdIo) { date(2026, 3, 7).format_into(sink, YEAR_MONTH) }
    assert_same failure, error.source
    assert_same failure, error.cause
    assert_equal "closed stream", error.message
    assert_equal 2, sink.calls, "time stops writing where the writer fails"
    assert_equal 1, sink.pieces.size, "what the sink took before stays taken"
  end

  def test_a_system_call_error_is_held_as_it_is
    failure = Errno::EPIPE.new
    error = assert_raises(StdIo) do
      date(2026, 3, 7).format_into(Recorder.new(fail_on: 1, error: failure), YEAR_MONTH)
    end
    assert_same failure, error.source
    assert_equal "Broken pipe", error.message
  end

  def test_a_closed_io_raises_std_io
    Tempfile.create("format_into") do |file|
      file.close
      error = assert_raises(StdIo) { date(2026, 3, 7).format_into(file, YEAR_MONTH) }
      assert_instance_of IOError, error.source
    end
  end

  def test_an_io_that_is_not_open_for_writing_raises_std_io
    File.open(File::NULL) do |file|
      error = assert_raises(StdIo) { date(2026, 3, 7).format_into(file, YEAR_MONTH) }
      assert_instance_of IOError, error.source
      assert_equal "not opened for writing", error.message
    end
  end

  def test_any_other_standard_error_becomes_an_io_error_of_its_message
    failure = RuntimeError.new("the sink broke")
    error = assert_raises(StdIo) do
      date(2026, 3, 7).format_into(Recorder.new(fail_on: 1, error: failure), YEAR_MONTH)
    end
    assert_instance_of IOError, error.source
    assert_equal "the sink broke", error.source.message
    assert_equal "the sink broke", error.message
    assert_same failure, error.cause
  end

  def test_an_exception_that_is_not_a_standard_error_passes_through
    fatal = Class.new(Exception) # rubocop:disable Lint/InheritException
    failure = fatal.new("not an error")
    raised = assert_raises(fatal) do
      date(2026, 3, 7).format_into(Recorder.new(fail_on: 1, error: failure), YEAR_MONTH)
    end
    assert_same failure, raised
    thrown = catch(:stop) do
      thrower = Class.new do
        def write(_piece)
          throw :stop, :thrown
        end
      end
      date(2026, 3, 7).format_into(thrower.new, YEAR_MONTH)
    end
    assert_equal :thrown, thrown
  end

  def test_time_s_own_failure_follows_what_the_sink_took
    sink = Recorder.new
    assert_raises(T::Error::Format::InsufficientTypeInformation) do
      date(2026, 3, 7).format_into(sink, T::FormatDescription.parse_owned(3, "[year]-[hour]"))
    end
    assert_equal "2026-", sink.pieces.join
  end

  def test_the_sink_s_failure_comes_before_time_s_own
    sink = Recorder.new(fail_on: 1, error: IOError.new("closed stream"))
    assert_raises(StdIo) do
      date(2026, 3, 7).format_into(sink, T::FormatDescription.parse_owned(3, "[year]-[hour]"))
    end
    assert_equal 1, sink.calls
  end

  def test_a_frozen_string_is_refused_before_formatting
    error = assert_raises(FrozenError) { date(2026, 3, 7).format_into("on ", YEAR_MONTH) }
    assert_equal "can't modify frozen String: \"on \"", error.message
  end
end
