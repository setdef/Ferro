# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# `format_into` on every type that formats: what time wrote reaches the
# sink as the bytes it wrote (doc/contributors/design/gems/time.md,
# "Formatting and parsing"), whatever text the sink already holds.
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
end
