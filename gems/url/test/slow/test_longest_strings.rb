# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# A Ruby on macOS has 64-bit lengths, as on Linux, and neither the gem nor
# url has code for macOS alone in what these tests call, so the file runs
# on Linux and Windows and not there.
return if RbConfig::CONFIG["host_os"].include?("darwin")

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
