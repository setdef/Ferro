# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"

# Ruby 4.0 on Windows, where a C long is 32 bits, builds no String past
# 2**31 - 1 bytes, ends the process in String#b of one that long, and raises
# ArgumentError in String#freeze of one. A String a caller passes must be
# held, frozen, without either. Ruby's dup of a String that has instance
# variables, as of a subclass's, copies it through String#replace, which
# ends the process the same way, so a String with an instance variable is
# among the Strings the tests pass.
# A Ruby with 64-bit lengths has no such limit, so the same test passes the
# first length that does not fit a 32-bit signed length, 2**31. The child
# process ends in Ruby itself, so each String is made and held in one, and
# its answer is checked here.
class TestLongStrings < Minitest::Test
  include UsageSuite

  # What each call holds of the String it is given, as the child prints it:
  # the length, the encoding, whether it is frozen, whether it is the
  # caller's own String, and its first and last bytes.
  #
  # The String's first and last bytes are 255 or 97 and the others zero.
  # String#* of one zero byte takes a zeroed buffer from calloc and writes
  # none of it (Ruby v4.0.10 string.c:2608-2620), so on Linux the child
  # holds almost none of a String of 2 GiB made this way, where one of "a"
  # holds all of it and takes a second to fill, and only a copy the call
  # writes costs its length. Windows still counts the whole buffer against
  # its commit limit.
  CHILD = <<~RUBY
    require "ferro/usage_lib"
    U = Ferro::UsageLib
    size = Integer(ARGV.fetch(0))
    kind = ARGV.fetch(2)
    binary = kind.start_with?("binary")
    source = (binary ? "\\0".b : "\\0") * size
    source.setbyte(0, binary ? 255 : 97)
    source.setbyte(size - 1, binary ? 255 : 97)
    source.instance_variable_set(:@marked, true) if kind.end_with?("_with_ivar")
    encoding = source.encoding
    held = case ARGV.fetch(1)
    when "named_source_name" then U::Miette::NamedSource.new(source, "x").name
    when "named_source_inner" then U::Miette::NamedSource.new("n", source).inner
    when "parse_value_string" then U::Parse::ParseValue::String.new(source).try_as_string
    when "parse_value_multi_string" then U::Parse::ParseValue::MultiString.new([source]).try_as_multi_string.first
    when "value_origin_env" then U::Parse::ValueOrigin::Env.new(source).deconstruct.first
    when "config_value_string" then U::Spec::Config::SpecConfigValue::String.new(source).deconstruct.first
    when "config_type_custom" then U::Spec::ConfigType::Base::Custom.new(source).deconstruct.first
    when "bytes" then U.const_get(:ErrorVariant).check(:bytes, source)
    when "path" then U.const_get(:ErrorVariant).check(:path, source)
    end
    puts [
      held.bytesize, held.encoding, held.frozen?, held.equal?(source), held.getbyte(0), held.getbyte(size - 1),
      source.frozen?, source.encoding == encoding, source.bytesize,
    ].inspect
  RUBY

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

  # The child's output and status, ended after the longer limit the lock
  # yields. It holds gigabytes, so it takes the lock that keeps two such
  # children, in any gem's tests, from running at once
  # (tasks/test_watchdog.rb), and the load of the machine stretches its
  # page faults (docs/contributors/design/gate.md, "Tests that hold
  # gigabytes").
  private def hold_in_child(size, call, kind)
    TestWatchdog.exclusive_memory(CHILD_LIMIT) { |limit| run_child(size, call, kind, limit) }
  end

  private def run_child(size, call, kind, limit)
    Open3.popen2e(UNBUNDLED, RbConfig.ruby, "-I", LIB, "-e", CHILD, size.to_s, call, kind) do |input, output, waiter|
      input.close
      reader = Thread.new { output.read.strip }
      timed_out = !waiter.join(limit)
      Process.kill(:KILL, waiter.pid) if timed_out
      # The reader ends at the end of the child's pipe, which its exit or
      # kill closes. popen2e closes the pipe when this block ends, under a
      # reader that has not read to the end, and Ruby reports that
      # reader's IOError, so it is joined on every way out.
      printed = reader.value
      flunk "#{call} outlived #{limit} seconds for #{size} bytes" if timed_out

      [printed, waiter.value]
    end
  end

  # [call, kind of String the caller passes, encoding the call holds, the
  # byte the String is made of].
  CALLS = [
    ["named_source_name", "utf8", Encoding::UTF_8, 97],
    ["named_source_inner", "utf8", Encoding::UTF_8, 97],
    ["parse_value_string", "utf8", Encoding::UTF_8, 97],
    ["parse_value_multi_string", "utf8", Encoding::UTF_8, 97],
    ["value_origin_env", "utf8", Encoding::UTF_8, 97],
    ["config_value_string", "utf8", Encoding::UTF_8, 97],
    ["config_type_custom", "utf8", Encoding::UTF_8, 97],
    ["bytes", "binary", Encoding::BINARY, 255],
    ["bytes", "utf8", Encoding::BINARY, 97],
    ["path", "binary", Encoding.find("filesystem"), 255],
    ["path", "utf8", Encoding.find("filesystem"), 97],
    ["path", "binary_with_ivar", Encoding.find("filesystem"), 255],
  ].freeze

  CALLS.each do |call, kind, held_encoding, byte|
    define_method("test_#{call}_holds_the_longest_#{kind}_string_frozen_without_ending_the_process") do
      size = wide_strings? ? 2 ** 31 : (2 ** 31) - 1

      output, status = hold_in_child(size, call, kind)

      assert_predicate status, :success?, "the child ended with #{status.inspect}: #{output}"
      assert_equal [size, held_encoding, true, false, byte, byte, false, true, size].inspect, output
    end
  end
end
