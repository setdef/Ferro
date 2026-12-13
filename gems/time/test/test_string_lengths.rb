# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# A String of the longest length the Ruby can build, in the places time's
# Ruby layer copies, freezes, compares, or slices one a caller gave it.
#
# Where a Ruby's lengths are 32 bits, as on Windows, it builds no String past
# 2**31 - 1 bytes, and ends the process in String#b, String#byteslice,
# String#replace, and dup of a subclass of one that long, and Ruby 4.0
# raises ArgumentError in String#freeze of it. A Ruby
# with 64-bit lengths has no such limit, so each test passes the first
# length that does not fit a 32-bit signed length, 2**31, which it handles
# as any other. Each String is made and used in a child Ruby, since the
# fault ends the process (in_child ends one that outlives its limit).
#
# The tests run one at a time, each in one child. Each String is zero bytes
# but for its ends (script), which costs memory only when a copy is written,
# where a String of "a" would take 2 GiB. The copies time's native layer
# makes are written, 2 GiB each, so each child holds gigabytes and takes the
# lock that keeps two such children, in any gem's tests, from running at
# once (in_child, tasks/test_watchdog.rb). No test calls format_into with an
# item of that length, which writes four copies, 8 GiB, at once (the item's,
# the native description's, the native output's and the answer's).
class TestStringLengths < Minitest::Test
  include TimeSuite

  FD = T::FormatDescription

  # Each child holds gigabytes (see the class comment), so it runs under
  # the longer limit the lock yields from the usual one.
  private def in_child(script, **)
    TestWatchdog.exclusive_memory(CHILD_LIMIT) { |limit| super(script, limit:, **) }
  end

  # The length each test passes.
  private def longest
    wide_strings? ? 2 ** 31 : (2 ** 31) - 1
  end

  # Whether this Ruby's Strings are longer than a 32-bit long holds: asking
  # for a buffer of 2**62 bytes, more than any machine has, raises RangeError
  # at once on a Ruby whose lengths are 32 bits, and NoMemoryError on one whose
  # lengths are wider, before either allocates anything. (A buffer of 2**31
  # bytes would cost 2 GiB that the process keeps.)
  private def wide_strings?
    String.new(capacity: 2 ** 62)
    true
  rescue RangeError
    false
  rescue NoMemoryError
    true
  end

  # The script's prelude: the length, a Literal and a StringLiteral of each
  # family, which Literal.new and StringLiteral.new copy from a String that
  # is gone when they return, and a String of a length whose first and last
  # bytes are +ends+ and whose others are zero. String#* of one zero byte
  # takes a zeroed buffer from calloc and writes none of it (Ruby v4.0.10
  # string.c:2608-2620), so on Linux the child holds almost none of a String
  # of 2 GiB made this way, where one of "a" holds all of it and takes a
  # second to fill, and only a copy time's Ruby layer writes costs its
  # length. Windows still counts the whole buffer against its commit limit.
  private def script(body)
    <<~RUBY
      size = #{longest}
      long = lambda do |length, ends, binary: false|
        string = (binary ? "\\0".b : "\\0") * length
        string.setbyte(0, ends)
        string.setbyte(length - 1, ends)
        string
      end
      fd = Ferro::Time::FormatDescription
      literal = ->(family, source) { fd.const_get(family).const_get(:LITERALS).fetch(:Literal).new(source) }
      text = ->(family, source) { fd.const_get(family)::StringLiteral.new(source) }
      #{body}
    RUBY
  end

  { "binary" => 255, "utf8" => 97 }.each do |kind, byte|
    define_method("test_a_literal_of_the_longest_#{kind}_string_is_held_frozen_and_binary") do
      answer = in_child(script(<<~RUBY))
        source = long.(size, #{byte}, binary: #{kind == 'binary'})
        field = literal.(:BorrowedFormatItem, source).deconstruct.first
        [
          field.bytesize, field.encoding.to_s, field.frozen?, field.equal?(source), field.getbyte(0), field.getbyte(size - 1),
          source.frozen?, source.bytesize,
        ]
      RUBY

      assert_equal [longest, Encoding::BINARY.to_s, true, false, byte, byte, false, longest], answer
    end
  end

  def test_a_string_literal_of_the_longest_string_is_held_frozen_and_utf8
    answer = in_child(script(<<~RUBY))
      source = long.(size, 97, binary: true)
      field = text.(:OwnedFormatItem, source).deconstruct.first
      [
        field.bytesize, field.encoding.to_s, field.frozen?, field.equal?(source), field.getbyte(size - 1),
        source.frozen?, source.encoding.to_s, source.bytesize,
      ]
    RUBY

    assert_equal [longest, "UTF-8", true, false, 97, false, Encoding::BINARY.to_s, longest], answer
  end

  # Comparing copies the Literal's bytes, so the Literal of the longest
  # String against a StringLiteral of one byte copies the longest String
  # as a comparison of two of them does, and holds one String of that
  # length, not three. The two that hold the same single byte answer true.
  %i[BorrowedFormatItem OwnedFormatItem].each do |family|
    define_method("test_a_#{family.to_s.downcase}_literal_of_the_longest_length_differs_from_a_string_literal_of_one_byte") do
      answer = in_child(script(<<~RUBY))
        bytes = literal.(:#{family}, long.(size, 97))
        GC.start
        string = text.(:#{family}, "a")
        [bytes == string, string == bytes, literal.(:#{family}, "a") == string, string == literal.(:#{family}, "a")]
      RUBY

      assert_equal [false, false, true, true], answer
    end
  end

  # The sink is not a String: write_into slices what time wrote by each
  # write call, and for one write of the longest String slices the whole of
  # it. It is called as format_into calls it, with what the native layer
  # answers, since format_into itself holds four copies of such a String
  # (the item's, the native description's, the native output's and the
  # answer's) where this holds one.
  def test_the_longest_string_time_wrote_is_written_to_a_sink_in_one_piece
    answer = in_child(script(<<~RUBY))
      sink = Object.new
      sink.instance_variable_set(:@sizes, [])
      def sink.write(piece) = @sizes << piece.bytesize
      count = Ferro::Time.const_get(:Arguments).write_into(sink, long.(size, 97), [size], size, nil)
      [count, sink.instance_variable_get(:@sizes)]
    RUBY

    assert_equal [longest, [longest]], answer
  end

  # More than one piece: write_into slices what time wrote by each write
  # call, and a slice of the longest String, not only the whole of it, ends
  # the process where lengths are 32 bits.
  def test_pieces_of_the_longest_string_time_wrote_are_written_to_a_sink_one_by_one
    answer = in_child(script(<<~RUBY))
      sink = Object.new
      sink.instance_variable_set(:@pieces, [])
      def sink.write(piece) = @pieces << [piece.bytesize, piece.getbyte(0), piece.getbyte(piece.bytesize - 1)]
      count = Ferro::Time.const_get(:Arguments).write_into(sink, long.(size, 97), [1, size], size, nil)
      [count, sink.instance_variable_get(:@pieces)]
    RUBY

    assert_equal [longest, [[1, 97, 97], [longest - 1, 0, 97]]], answer
  end

  # Ruby copies a String that has instance variables, as it copies a
  # subclass's instance, through String#replace, which ends the process the
  # same way, so a text argument with one is copied by the native layer too.
  def test_a_string_literal_of_the_longest_string_with_an_instance_variable_is_held_frozen_and_utf8
    answer = in_child(script(<<~RUBY))
      source = long.(size, 97)
      source.instance_variable_set(:@marked, true)
      field = text.(:OwnedFormatItem, source).deconstruct.first
      [field.bytesize, field.encoding.to_s, field.frozen?, field.equal?(source), field.instance_variables, source.bytesize]
    RUBY

    assert_equal [longest, "UTF-8", true, false, [], longest], answer
  end

  # The sink is a String: format_into appends to the caller's own, whatever
  # it holds, and the sum of its length and time's is the longest a String
  # holds when the String is one byte short of it and time writes one. The
  # String starts with a character of two bytes, and keeps its encoding.
  def test_a_byte_appended_to_a_string_one_byte_short_of_the_longest_makes_the_longest
    answer = in_child(script(<<~RUBY))
      output = long.(size - 1, 97)
      output.setbyte(0, 0xC3)
      output.setbyte(1, 0xA9)
      GC.start
      count = Ferro::Time::Date::MIN.format_into(output, [literal.(:BorrowedFormatItem, "z")])
      [count, output.bytesize, output.encoding.to_s, output.getbyte(0), output.getbyte(size - 2), output.getbyte(size - 1)]
    RUBY

    assert_equal [1, longest, "UTF-8", 0xC3, 97, 122], answer
  end

  # A short String that time's output makes exactly the longest one is
  # appended to, not refused. Ruby 4.0 on Windows ends the process in
  # String#append_as_bytes for such a result whatever the String's length
  # (setdef/Ferro#406), so the gem joins the bytes in a new String and gives
  # the output a copy of it. The child holds what time wrote, the joined
  # String, and the output that comes to share it: two at most.
  def test_the_longest_string_time_wrote_is_appended_to_a_short_string
    answer = in_child(script(<<~RUBY))
      output = +"x"
      count = Ferro::Time.const_get(:Arguments).write_into(output, long.(size - 1, 97), [size - 1], size - 1, nil)
      [count, output.bytesize, output.getbyte(0), output.getbyte(size - 1)]
    RUBY

    assert_equal [longest - 1, longest, 120, 97], answer
  end
end
