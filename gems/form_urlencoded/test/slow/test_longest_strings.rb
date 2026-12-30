# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# A Ruby on macOS has 64-bit lengths, as on Linux, and neither the gem nor
# form_urlencoded has code for macOS alone in what these tests call, so the file runs
# on Linux and Windows and not there.
return if RbConfig::CONFIG["host_os"].include?("darwin")

# The Strings a caller passes that take the whole of a Ruby's String
# length. Ruby 4.0 on Windows, where a C long is 32 bits, ends the process
# in String#byteslice of any part of a String of 2**31 - 1 bytes, in
# String#bytesplice and String#<< of one that another String shares, and
# raises ArgumentError in String#freeze of one (longest_string_size), so the
# gem copies, slices, cuts, and freezes a caller's
# String without them.
#
# Each test runs one child, since the fault ends the process, and the tests
# run one after another, so the Strings of one child are gone before the
# next begins. A child makes the one String of the test's length that it
# needs, of zero bytes (long_string_source), so that only the copies the
# gem writes of it cost memory, and holds those beside it: the tests'
# comments say how many.
class TestLongestStrings < Minitest::Test
  include FormUrlencodedSuite

  # The longest String this Ruby holds, or the first one past 32 bits where
  # its lengths are wider. Ruby 4.0 on Windows, where a C long is 32 bits,
  # builds none past 2**31 - 1 bytes, and its String#byteslice and
  # String#freeze go wrong on one of exactly that length, so a test of that
  # length is the test of the fault. A Ruby with 64-bit lengths has no such
  # limit, so the same test passes it 2**31, which it treats as any other.
  # Asking for a buffer of 2**62 bytes, more than any machine has, raises
  # RangeError at once on a Ruby whose lengths are 32 bits, and NoMemoryError
  # on one whose lengths are wider, before either allocates anything.
  private def longest_string_size
    String.new(capacity: 2 ** 62)
    2 ** 31
  rescue RangeError
    (2 ** 31) - 1
  rescue NoMemoryError
    2 ** 31
  end

  # Ruby source for a String of +size+ bytes, binary or UTF-8, whose first
  # and last bytes are +byte+ and whose others are zero. String#* of one
  # zero byte takes a zeroed buffer from calloc and writes none of it (Ruby
  # v4.0.10 string.c:2608-2620), so on Linux a child holds almost none of a
  # String of 2 GiB made this way, and only a copy the code under test writes
  # costs its length. Windows still counts the whole buffer against its
  # commit limit.
  private def long_string_source(size, byte, binary:)
    zero = binary ? '"\0".b' : '"\0"'
    "(#{zero} * #{size}).tap { |s| s.setbyte(0, #{byte}); s.setbyte(#{size - 1}, #{byte}) }"
  end

  # How long a child may run before it is killed, in seconds: well under
  # the watchdog's limit.
  CHILD_LIMIT = 40

  # Runs +script+ in a fresh Ruby that finds the gem through its load
  # path, and returns the value its last expression writes as JSON. The
  # child reads its program from standard input, as in_child does, and a
  # child still running after its limit is killed and the test fails.
  #
  # A child that holds gigabytes (+gigabytes+) runs under
  # TestWatchdog.exclusive_memory; one that holds megabytes does not wait
  # for it.
  private def in_long_child(script, gigabytes: false)
    return run_long_child(script, CHILD_LIMIT) unless gigabytes

    TestWatchdog.exclusive_memory(CHILD_LIMIT) { |limit| run_long_child(script, limit) }
  end

  private def run_long_child(script, limit)
    child = <<~RUBY
      $LOAD_PATH.unshift(*#{LIBS.inspect})
      require "ferro/form_urlencoded"
      require "json"
      Warning[:experimental] = false
      value = eval(#{script.dump}, TOPLEVEL_BINDING)
      $stdout.binmode.write(JSON.generate(value))
    RUBY
    Open3.popen3(UNBUNDLED, RbConfig.ruby, "-") do |stdin, stdout, stderr, thread|
      stdin.binmode.write(child)
      stdin.close
      output = Thread.new { stdout.binmode.read }
      errors = Thread.new { stderr.read }
      timed_out = !thread.join(limit)
      Process.kill(:KILL, thread.pid) if timed_out
      answer = output.value
      messages = errors.value
      flunk "the child Ruby ran past #{limit} s and was killed: #{messages}" if timed_out
      raise "the child Ruby failed: #{messages}" unless thread.value.success?

      JSON.parse(answer)
    end
  end

  # Ruby source for a String of +size+ zero bytes that nothing has written
  # to. Ruby 4.1 on Windows, where a C long is 32 bits, ends the process in
  # String#byteslice of any part of one that is that long, but not of the
  # part from its start of one that setbyte has written to (long_string_source
  # does), which no longer shares its bytes.
  private def untouched_string_source(size)
    %(("\\0" * #{size}))
  end

  # A String made from another shares its bytes with it, and Ruby 4.0 on
  # Windows goes wrong in more calls on one of 2**31 - 1 bytes that is
  # shared than on one that is not, so each target is both.
  { "unshared bytes" => "", "shared bytes" => ".dup" }.each do |sharing, copy|
    name = sharing.tr(" ", "_")

    # A serializer whose target is not UTF-8 reads the target's first
    # start_position bytes as text, here all of the target's, and replaces
    # the target with the serializer's answer. The child holds the target,
    # the text the native layer reads from it, and its answer: three Strings
    # of the test's length at most.
    define_method("test_a_serializer_over_the_longest_non_utf8_string_with_#{name}_reads_its_prefix") do
      size = longest_string_size
      answer = in_long_child(<<~RUBY, gigabytes: true)
        target = #{long_string_source(size, 97, binary: false)}.force_encoding(Encoding::US_ASCII)#{copy}
        finished = Ferro::FormUrlencoded::Serializer.for_suffix(target, #{size}).clear.finish
        [finished.bytesize, finished.getbyte(0), finished.getbyte(#{size - 1})]
      RUBY

      assert_equal [size, 97, 97], answer
    end

    # Cutting a UTF-8 target back to its start cuts all of it. The child
    # holds the one String of the test's length.
    define_method("test_a_serializer_over_the_longest_utf8_string_with_#{name}_cuts_all_of_it") do
      size = longest_string_size
      answer = in_long_child(<<~RUBY)
        Ferro::FormUrlencoded::Serializer.for_suffix(#{long_string_source(size, 97, binary: false)}#{copy}, 0).clear.finish.bytesize
      RUBY

      assert_equal 0, answer
    end

    # Cutting one back to its end cuts none of it. The child holds the one
    # String of the test's length.
    define_method("test_a_serializer_over_the_longest_utf8_string_with_#{name}_cuts_none_of_it") do
      size = longest_string_size
      answer = in_long_child(<<~RUBY)
        kept = Ferro::FormUrlencoded::Serializer.for_suffix(#{long_string_source(size, 97, binary: false)}#{copy}, #{size}).clear.finish
        [kept.bytesize, kept.getbyte(#{size - 1})]
      RUBY

      assert_equal [size, 97], answer
    end

    # Cutting one back to all but its last byte cuts a part of it, which
    # String#byteslice cannot slice from a String that long where Ruby's
    # lengths are 32 bits, and the String is one that nothing has written
    # to (untouched_string_source). The child holds the one String of the
    # test's length, and the gem's prefix of it: two at most.
    define_method("test_a_serializer_over_the_longest_utf8_string_with_#{name}_cuts_its_last_byte") do
      size = longest_string_size
      answer = in_long_child(<<~RUBY, gigabytes: true)
        kept = Ferro::FormUrlencoded::Serializer.for_suffix(#{untouched_string_source(size)}#{copy}, #{size - 1}).clear.finish
        [kept.bytesize, kept.getbyte(0), kept.getbyte(#{size - 2})]
      RUBY

      assert_equal [size - 1, 0, 0], answer
    end

    # A serializer whose target is not UTF-8 reads the target's first
    # start_position bytes as text, here all but the last, so the prefix is a
    # part of the target, one that nothing has written to. The child holds
    # the target, the prefix, the text the native layer reads from it, and
    # its answer.
    define_method("test_a_serializer_over_the_longest_non_utf8_string_with_#{name}_reads_all_but_its_last_byte") do
      size = longest_string_size
      answer = in_long_child(<<~RUBY, gigabytes: true)
        target = #{untouched_string_source(size)}.force_encoding(Encoding::US_ASCII)#{copy}
        finished = Ferro::FormUrlencoded::Serializer.for_suffix(target, #{size - 1}).clear.finish
        [finished.bytesize, finished.getbyte(0), finished.getbyte(#{size - 2})]
      RUBY

      assert_equal [size - 1, 0, 0], answer
    end

    # Appending nothing leaves a UTF-8 target as it is. The child holds the
    # one String of the test's length.
    define_method("test_a_serializer_over_the_longest_utf8_string_with_#{name}_appends_nothing") do
      size = longest_string_size
      answer = in_long_child(<<~RUBY)
        finished = Ferro::FormUrlencoded::Serializer.for_suffix(#{long_string_source(size, 97, binary: false)}#{copy}, 0).extend_pairs([]).finish
        [finished.bytesize, finished.getbyte(#{size - 1})]
      RUBY

      assert_equal [size, 97], answer
    end

    # Appending to a UTF-8 target of this Ruby's longest length gives what
    # String#<< gives for the same call on a String that shares nothing: its
    # ArgumentError where this Ruby's lengths are 32 bits, and the longer
    # String where they are not. The child holds the one String of the
    # test's length, and on a Ruby with wide lengths the longer one beside
    # it while the append copies a shared target: two at most.
    define_method("test_a_serializer_over_the_longest_utf8_string_with_#{name}_appends_a_tail") do
      size = longest_string_size
      answer = in_long_child(<<~RUBY, gigabytes: true)
        target = #{long_string_source(size, 97, binary: false)}#{copy}
        serializer = Ferro::FormUrlencoded::Serializer.for_suffix(target, 0)
        begin
          finished = serializer.extend_pairs([["b", "c"]]).finish
          [finished.bytesize, finished.getbyte(#{size})]
        rescue ArgumentError => error
          [error.class.name, error.message, target.bytesize]
        end
      RUBY

      expected = (size == (2 ** 31) - 1) ? ["ArgumentError", "string sizes too big", size] : [size + 4, 38]
      assert_equal expected, answer
    end

    # The append asks no buffer of 2**31 bytes or more of Ruby that it is
    # given, as the check that its lengths are 32 bits does not: one that is
    # given costs its size in memory, kept until a garbage collection.
    define_method("test_a_serializer_over_the_longest_utf8_string_with_#{name}_appends_a_tail_asking_no_buffer_it_is_given") do
      size = longest_string_size
      answer = in_long_child(<<~RUBY, gigabytes: true)
        given = []
        String.singleton_class.prepend(Module.new do
          define_method(:new) do |*arguments, **options|
            super(*arguments, **options).tap { given << options[:capacity].to_i }
          end
        end)
        target = #{long_string_source(size, 97, binary: false)}#{copy}
        begin
          Ferro::FormUrlencoded::Serializer.for_suffix(target, 0).extend_pairs([["b", "c"]]).finish
        rescue ArgumentError
          nil
        end
        given.max.to_i
      RUBY

      assert_operator answer, :<, 2 ** 31
    end
  end

  # Appending a tail that makes a short String exactly the longest one this
  # Ruby holds. Ruby 4.0 on Windows ends the process in String#<< for such a
  # result whether or not the target shares its bytes (setdef/Ferro#406), so
  # the gem joins the bytes in a new String and gives the target a copy of
  # it. The key is of letters, which form_urlencoded writes as they are, so
  # that the tail is as long as the key and "=c". The child holds the key,
  # the native layer's text of it, the tail, and the target that grows to a
  # copy of it: four Strings of the test's length at most.
  def test_a_serializer_over_an_empty_string_with_a_pair_making_the_longest_string_appends_it
    size = longest_string_size
    answer = in_long_child(<<~RUBY, gigabytes: true)
      finished = Ferro::FormUrlencoded::Serializer.for_suffix(+"", 0).append_pair("a" * #{size - 2}, "c").finish
      [finished.bytesize, finished.getbyte(#{size - 1}), finished.encoding.to_s]
    RUBY

    assert_equal [size, 99, "UTF-8"], answer
  end

  # A result one byte shorter is appended as Ruby appends it.
  def test_a_serializer_over_an_empty_string_with_a_pair_making_a_string_one_byte_short_of_the_longest_appends_it
    size = longest_string_size - 1
    answer = in_long_child(<<~RUBY, gigabytes: true)
      finished = Ferro::FormUrlencoded::Serializer.for_suffix(+"", 0).append_pair("a" * #{size - 2}, "c").finish
      [finished.bytesize, finished.getbyte(#{size - 1})]
    RUBY

    assert_equal [size, 99], answer
  end

  # byte_serialize holds a frozen copy of the input, which #peek and
  # #size_hint slice for the bytes left. The child holds the input, the
  # gem's copy of it, and the native layer's: three Strings of the test's
  # length at most.
  def test_a_byte_serialize_of_the_longest_string_peeks_and_gives_its_size_hint
    size = longest_string_size
    answer = in_long_child(<<~RUBY, gigabytes: true)
      input = #{long_string_source(size, 97, binary: false)}
      input.setbyte(0, 32)
      iterator = Ferro::FormUrlencoded.byte_serialize(input)
      [iterator.peek, iterator.size_hint, iterator.next]
    RUBY

    assert_equal ["+", [1, size], "+"], answer
  end

  # After #next, #peek leaves the iterator at a byte past the start of the
  # input, so #size_hint slices the rest of the input from there, a part of
  # a String that String#byteslice cannot slice where Ruby's lengths are 32
  # bits. The child holds the input, the gem's copy of it, the native
  # layer's, and the slice: four Strings of the test's length at most.
  def test_a_byte_serialize_of_the_longest_string_gives_its_size_hint_after_a_peek_past_the_start
    size = longest_string_size
    answer = in_long_child(<<~RUBY, gigabytes: true)
      input = #{long_string_source(size, 97, binary: false)}
      input.setbyte(0, 32)
      iterator = Ferro::FormUrlencoded.byte_serialize(input)
      [iterator.next, iterator.peek, iterator.size_hint]
    RUBY

    assert_equal ["+", "%00", [1, size - 1]], answer
  end
end
