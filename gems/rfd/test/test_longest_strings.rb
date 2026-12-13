# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"

# The Strings a caller passes that take the whole of a Ruby's String
# length. Where lengths are 32 bits, as on Windows, a Ruby's own copy of a
# String of exactly 2**31 - 1 bytes ends the process (String#b, String#dup
# of a subclass, and String.new with an encoding on Ruby's master), and
# Ruby 4.0 raises ArgumentError in String#freeze and String#-@ of one, so
# the gem copies a caller's String in its native layer and freezes it
# without them (longest_string_size, in test_helper.rb). Each test runs in
# a child, since the fault ends the process, and the tests run one after
# another. A child makes the one String of the test's length that it needs,
# of zero bytes (long_string_source), and holds in memory the copies the
# gem writes of it, 2 GiB each, so each test holds gigabytes.
class TestLongestStrings < Minitest::Test
  include RfdSuite

  # Runs +script+ in a fresh Ruby that finds the gem through its load
  # path, and returns the value its last expression writes as JSON. The
  # child reads its program from standard input, as in_child does, and a
  # child still running after its limit is killed and the test fails.
  #
  # A child that holds gigabytes (+gigabytes+) takes the lock that keeps two
  # such children, in any gem's tests, from running at once
  # (tasks/test_watchdog.rb); one that holds megabytes does not wait for it.
  # Its limit is the longer one the lock yields, since the load of the
  # machine stretches its page faults (docs/contributors/design/gate.md,
  # "Tests that hold gigabytes").
  private def in_long_child(script, gigabytes: false)
    return run_long_child(script, CHILD_LIMIT) unless gigabytes

    TestWatchdog.exclusive_memory(CHILD_LIMIT) { |limit| run_long_child(script, limit) }
  end

  private def run_long_child(script, limit)
    child = <<~RUBY
      $LOAD_PATH.unshift(#{LIB.dump})
      require "ferro/rfd"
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

  { "binary" => 255, "utf8" => 97 }.each do |kind, byte|
    # The bytes of a write are a frozen binary copy of the caller's String.
    define_method("test_the_longest_#{kind}_string_is_written_as_frozen_binary_bytes") do
      size = longest_string_size
      answer = in_long_child(<<~RUBY, gigabytes: true)
        source = #{long_string_source(size, byte, binary: kind == 'binary')}
        encoding = source.encoding
        bytes = Ferro::Rfd.__send__(:bytes, source)
        [bytes.bytesize, bytes.encoding == Encoding::BINARY, bytes.frozen?, bytes.equal?(source), bytes.getbyte(0), bytes.getbyte(#{size - 1}),
         source.frozen?, source.encoding == encoding, source.bytesize]
      RUBY

      assert_equal [size, true, true, false, byte, byte, false, true, size], answer
    end
  end

  # A text argument, which must be UTF-8 text, is a frozen String of the same
  # encoding.
  def test_the_longest_text_string_is_taken_as_frozen_text
    size = longest_string_size
    answer = in_long_child(<<~RUBY, gigabytes: true)
      source = #{long_string_source(size, 97, binary: false)}
      text = Ferro::Rfd.__send__(:string, source)
      [text.bytesize, text.encoding.name, text.frozen?, text.equal?(source), text.getbyte(0), text.getbyte(#{size - 1}),
       source.frozen?, source.bytesize]
    RUBY

    assert_equal [size, "UTF-8", true, false, 97, 97, false, size], answer
  end
end
