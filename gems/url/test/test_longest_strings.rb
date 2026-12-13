# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# The Strings a caller passes that take the whole of a Ruby's String
# length. Ruby 4.0 on Windows, where a C long is 32 bits, ends the process
# in String#byteslice of any part of a String of 2**31 - 1 bytes, in
# String#bytesplice and String#<< of one that another String shares, and
# raises ArgumentError in String#freeze of one (longest_string_size, in
# test_helper.rb), so the gem copies, slices, cuts, and freezes a caller's
# String without them.
#
# Each test runs one child, since the fault ends the process, and the tests
# run one after another, so the Strings of one child are gone before the
# next begins. A child makes the one String of the test's length that it
# needs, of zero bytes (long_string_source), so that only the copies the
# gem writes of it cost memory, and holds those beside it: the tests'
# comments say how many.
class TestLongestStrings < Minitest::Test
  include UrlSuite

  # Runs +script+ in a fresh Ruby that finds the gem through its load
  # path, and returns the value its last expression writes as JSON. The
  # child reads its program from standard input, as in_child does, and a
  # child still running after CHILD_LIMIT seconds is killed and the test fails.
  #
  # A child that holds gigabytes (+gigabytes+) takes the lock that keeps two
  # such children, in any gem's tests, from running at once
  # (tasks/test_watchdog.rb); one that holds megabytes does not wait for it.
  private def in_long_child(script, gigabytes: false)
    return run_long_child(script) unless gigabytes

    TestWatchdog.exclusive_memory { run_long_child(script) }
  end

  private def run_long_child(script)
    child = <<~RUBY
      $LOAD_PATH.unshift(#{LIB.dump})
      require "ferro/url"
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
      timed_out = !thread.join(CHILD_LIMIT)
      Process.kill(:KILL, thread.pid) if timed_out
      answer = output.value
      messages = errors.value
      flunk "the child Ruby ran past #{CHILD_LIMIT} s and was killed: #{messages}" if timed_out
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
        finished = Ferro::Url::FormUrlencoded::Serializer.for_suffix(target, #{size}).clear.finish
        [finished.bytesize, finished.getbyte(0), finished.getbyte(#{size - 1})]
      RUBY

      assert_equal [size, 97, 97], answer
    end

    # Cutting a UTF-8 target back to its start cuts all of it. The child
    # holds the one String of the test's length.
    define_method("test_a_serializer_over_the_longest_utf8_string_with_#{name}_cuts_all_of_it") do
      size = longest_string_size
      answer = in_long_child(<<~RUBY)
        Ferro::Url::FormUrlencoded::Serializer.for_suffix(#{long_string_source(size, 97, binary: false)}#{copy}, 0).clear.finish.bytesize
      RUBY

      assert_equal 0, answer
    end

    # Cutting one back to its end cuts none of it. The child holds the one
    # String of the test's length.
    define_method("test_a_serializer_over_the_longest_utf8_string_with_#{name}_cuts_none_of_it") do
      size = longest_string_size
      answer = in_long_child(<<~RUBY)
        kept = Ferro::Url::FormUrlencoded::Serializer.for_suffix(#{long_string_source(size, 97, binary: false)}#{copy}, #{size}).clear.finish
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
        kept = Ferro::Url::FormUrlencoded::Serializer.for_suffix(#{untouched_string_source(size)}#{copy}, #{size - 1}).clear.finish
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
        finished = Ferro::Url::FormUrlencoded::Serializer.for_suffix(target, #{size - 1}).clear.finish
        [finished.bytesize, finished.getbyte(0), finished.getbyte(#{size - 2})]
      RUBY

      assert_equal [size - 1, 0, 0], answer
    end

    # Appending nothing leaves a UTF-8 target as it is. The child holds the
    # one String of the test's length.
    define_method("test_a_serializer_over_the_longest_utf8_string_with_#{name}_appends_nothing") do
      size = longest_string_size
      answer = in_long_child(<<~RUBY)
        finished = Ferro::Url::FormUrlencoded::Serializer.for_suffix(#{long_string_source(size, 97, binary: false)}#{copy}, 0).extend_pairs([]).finish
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
        serializer = Ferro::Url::FormUrlencoded::Serializer.for_suffix(target, 0)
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
          Ferro::Url::FormUrlencoded::Serializer.for_suffix(target, 0).extend_pairs([["b", "c"]]).finish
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
  # the gem raises String#<<'s ArgumentError for it, as for a longer one,
  # where this Ruby's lengths are 32 bits, and appends the tail where they
  # are not. The key is of letters, which form_urlencoded writes as they are,
  # so that the tail is as long as the key and "=c". The child holds the key,
  # the native layer's text of it, the tail, and the target that grows to a
  # copy of it: four Strings of the test's length at most.
  def test_a_serializer_over_an_empty_string_with_a_pair_making_the_longest_string_appends_it_or_refuses_it
    size = longest_string_size
    answer = in_long_child(<<~RUBY, gigabytes: true)
      target = +""
      serializer = Ferro::Url::FormUrlencoded::Serializer.for_suffix(target, 0)
      begin
        finished = serializer.append_pair("a" * #{size - 2}, "c").finish
        [finished.bytesize, finished.getbyte(#{size - 1})]
      rescue ArgumentError => error
        [error.class.name, error.message, target.bytesize]
      end
    RUBY

    expected = (size == (2 ** 31) - 1) ? ["ArgumentError", "string sizes too big", 0] : [size, 99]
    assert_equal expected, answer
  end

  # A result one byte shorter is appended, so that the gem refuses no more
  # than Ruby ends the process for.
  def test_a_serializer_over_an_empty_string_with_a_pair_making_a_string_one_byte_short_of_the_longest_appends_it
    size = longest_string_size - 1
    answer = in_long_child(<<~RUBY, gigabytes: true)
      finished = Ferro::Url::FormUrlencoded::Serializer.for_suffix(+"", 0).append_pair("a" * #{size - 2}, "c").finish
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
      iterator = Ferro::Url::FormUrlencoded.byte_serialize(input)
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
      iterator = Ferro::Url::FormUrlencoded.byte_serialize(input)
      [iterator.next, iterator.peek, iterator.size_hint]
    RUBY

    assert_equal ["+", "%00", [1, size - 1]], answer
  end

  # A segment pushed to a URL is kept, frozen, to show in #debug. The child
  # holds the segment, the gem's copy of it, and the native layer's: three
  # Strings of the test's length at most. The segment is "a", which url
  # writes as it is, where it would write each zero byte as three.
  def test_a_path_segment_of_the_longest_string_is_pushed
    size = longest_string_size
    answer = in_long_child(<<~RUBY, gigabytes: true)
      url = Ferro::Url::Url.parse("http://example.com/")
      url.path_segments_mut { |segments| segments.push("a" * #{size}) }.equal?(url)
      true
    RUBY

    assert answer
  end

  # Ruby copies a String that has instance variables, as it copies a
  # subclass's instance, through String#replace, which ends the process the
  # same way as the copies above, so the segment is copied by the native
  # layer.
  def test_a_path_segment_of_the_longest_string_with_an_instance_variable_is_pushed
    size = longest_string_size
    answer = in_long_child(<<~RUBY, gigabytes: true)
      segment = "a" * #{size}
      segment.instance_variable_set(:@marked, true)
      url = Ferro::Url::Url.parse("http://example.com/")
      url.path_segments_mut { |segments| segments.push(segment) }.equal?(url)
      true
    RUBY

    assert answer
  end
end
