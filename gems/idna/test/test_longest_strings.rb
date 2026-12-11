# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# The Strings a caller lends the gem to append to, at the whole of a Ruby's
# String length. Ruby 4.0 on Windows, where a C long is 32 bits, ends the
# process in String#<< onto a String of 2**31 - 1 bytes, its longest, that
# another String shares (longest_string_size, in test_helper.rb). Where an
# append would make the String longer than that Ruby's Strings, the gem
# raises the ArgumentError that String#<< raises for a String that shares
# nothing, before it appends.
#
# Each test runs one child, since the fault ends the process, and the tests
# run one after another, so the Strings of one child are gone before the
# next begins. A child makes the one String of the test's length that it
# needs, of zero bytes (long_string_source), so that only the copies the gem
# and Ruby write of it cost memory: the tests' comments say how many.
class TestLongestStrings < Minitest::Test
  include IdnaSuite

  # Runs +script+ in a fresh Ruby that finds the gem through its load
  # path, and returns the value its last expression writes as JSON. The
  # child reads its program from standard input, as in_child does, and a
  # child still running after CHILD_LIMIT seconds is killed and the test
  # fails. A child holds gigabytes, so it takes the lock that keeps two such
  # children, in any gem's tests, from running at once
  # (tasks/test_watchdog.rb).
  private def in_long_child(script)
    TestWatchdog.exclusive_memory { run_long_child(script) }
  end

  private def run_long_child(script)
    child = <<~RUBY
      $LOAD_PATH.unshift(#{LIB.dump})
      require "ferro/idna"
      require "json"
      Warning[:experimental] = false
      Warning[:deprecated] = false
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

  # How long a child may run before it is killed, in seconds: well under
  # the watchdog's limit.
  CHILD_LIMIT = 40

  # What a child answers for an append of +text+ to a String of +size+
  # bytes: String#<<'s ArgumentError where this Ruby's lengths are 32 bits,
  # and the longer String where they are not.
  private def appended_or_refused(size, text)
    if size == (2 ** 31) - 1
      ["ArgumentError", "string sizes too big", size]
    else
      [size + text.bytesize, text]
    end
  end

  # What a child answers for an append to a String of +before+ bytes whose
  # result would be +size+ bytes: String#<<'s ArgumentError where the result
  # would be 2**31 - 1 bytes or more and this Ruby's lengths are 32 bits,
  # since Ruby 4.0 on Windows ends the process in String#<< of a short String
  # whose result is exactly 2**31 - 1 bytes (setdef/Ferro#406), and the
  # String where they are not. The answer's last items are the String's
  # length and last byte, which a refused append leaves as it was.
  private def written_or_refused(size, before: 0)
    if size == (2 ** 31) - 1
      ["ArgumentError", "string sizes too big", before]
    else
      [size, 97]
    end
  end

  # idna returns a domain of lowercase letters unchanged, so an empty out
  # that the gem appends it to becomes a String as long as the domain. The
  # child holds the domain and the out that grows to a copy of it, and the
  # native layer's own copy of the domain: three at most.
  %i[to_ascii to_unicode].each do |method|
    define_method("test_idna_#{method}_of_the_longest_domain_with_an_empty_out_writes_the_domain") do
      size = longest_string_size
      answer = in_long_child(<<~RUBY)
        domain = "a" * #{size}
        out = +""
        begin
          Ferro::Idna::Idna.default.#{method}(domain, out)
          [out.bytesize, out.getbyte(#{size - 1})]
        rescue ArgumentError => error
          [error.class.name, error.message, out.bytesize]
        end
      RUBY

      assert_equal written_or_refused(size), answer
    end
  end

  # A result one byte shorter than the longest String is appended, so the
  # gem refuses no more than Ruby ends the process for.
  def test_idna_to_ascii_of_a_domain_one_byte_short_of_the_longest_with_an_empty_out_writes_the_domain
    size = longest_string_size - 1
    answer = in_long_child(<<~RUBY)
      domain = "a" * #{size}
      out = +""
      Ferro::Idna::Idna.default.to_ascii(domain, out)
      [out.bytesize, out.getbyte(#{size - 1})]
    RUBY

    assert_equal [size, 97], answer
  end

  # A domain of lowercase letters whose last label, "aA", idna rewrites to
  # "aa", so that the output is a new String that the sink is not a copy of,
  # and 64 bytes shorter than the longest String, so that the sink of 64
  # bytes makes it exactly that long. The letters before the last label pass
  # through, which costs no more than their length: rewriting one label of
  # 2**31 - 1 bytes held about 35 GB on Windows. idna writes all of the
  # output but its last "a" in one piece, and the "a" in another, so the
  # sink takes the first piece, and where lengths are 32 bits the gem
  # refuses the second. The child holds the domain, the native layer's copy
  # of it, the first piece, and the sink that grows to a copy of it: four at
  # most.
  def test_uts46_process_with_a_domain_rewritten_to_fill_the_longest_sink_writes_the_output
    size = longest_string_size
    answer = in_long_child(<<~RUBY)
      domain = ("a" * #{size - 64}).tap { |s| s.setbyte(#{size - 67}, 46); s.setbyte(#{size - 65}, 65) }
      sink = "." * 64
      begin
        Ferro::Idna::Uts46::Uts46.new.process(domain, Ferro::Idna::Uts46::AsciiDenyList::URL,
          Ferro::Idna::Uts46::Hyphens::Allow, Ferro::Idna::Uts46::ErrorPolicy::MarkErrors, ->(*) { true }, sink, nil)
        [sink.bytesize, sink.getbyte(#{size - 1})]
      rescue ArgumentError => error
        [error.class.name, error.message, sink.bytesize]
      end
    RUBY

    assert_equal written_or_refused(size, before: size - 1), answer
  end

  # A String made from another shares its bytes with it, and Ruby 4.0 on
  # Windows goes wrong in more calls on one of 2**31 - 1 bytes that is
  # shared than on one that is not, so each target is both.
  { "unshared bytes" => "", "shared bytes" => ".dup" }.each do |sharing, copy|
    name = sharing.tr(" ", "_")

    # The child holds the String lent as out, the copy the native layer
    # reads of it, and on a Ruby with wide lengths the longer one beside
    # them while the append copies a shared String: three at most.
    %i[to_ascii to_unicode].zip(["xn--bcher-kva.example", "bücher.example"]).each do |method, text|
      domain = (method == :to_ascii) ? "bücher.example" : "xn--bcher-kva.example"

      define_method("test_idna_#{method}_with_the_longest_out_with_#{name}_appends_the_domain") do
        size = longest_string_size
        answer = in_long_child(<<~RUBY)
          out = #{long_string_source(size, 97, binary: false)}#{copy}
          begin
            Ferro::Idna::Idna.default.#{method}(#{domain.dump}, out)
            [out.bytesize, out.byteslice(#{size}, #{text.bytesize})]
          rescue ArgumentError => error
            [error.class.name, error.message, out.bytesize]
          end
        RUBY

        assert_equal appended_or_refused(size, text), answer
      end
    end

    # The two sinks of Uts46#process: the child holds the sink, the copy the
    # native layer makes of nothing (a sink is not read), and on a Ruby with
    # wide lengths the longer String beside it: two at most.
    define_method("test_uts46_process_with_the_longest_sink_with_#{name}_writes_the_output") do
      size = longest_string_size
      answer = in_long_child(<<~RUBY)
        sink = #{long_string_source(size, 97, binary: false)}#{copy}
        begin
          Ferro::Idna::Uts46::Uts46.new.process("Bücher.example", Ferro::Idna::Uts46::AsciiDenyList::URL,
            Ferro::Idna::Uts46::Hyphens::Allow, Ferro::Idna::Uts46::ErrorPolicy::MarkErrors, ->(*) { true }, sink, nil)
          [sink.bytesize, sink.byteslice(#{size}, 15)]
        rescue ArgumentError => error
          [error.class.name, error.message, sink.bytesize]
        end
      RUBY

      assert_equal appended_or_refused(size, "bücher.example"), answer
    end

    define_method("test_uts46_process_with_the_longest_ascii_sink_with_#{name}_writes_the_output") do
      size = longest_string_size
      answer = in_long_child(<<~RUBY)
        ascii_sink = #{long_string_source(size, 97, binary: false)}#{copy}
        begin
          Ferro::Idna::Uts46::Uts46.new.process("Bücher.example", Ferro::Idna::Uts46::AsciiDenyList::URL,
            Ferro::Idna::Uts46::Hyphens::Allow, Ferro::Idna::Uts46::ErrorPolicy::MarkErrors, ->(*) { true }, +"", ascii_sink)
          [ascii_sink.bytesize, ascii_sink.byteslice(#{size}, 21)]
        rescue ArgumentError => error
          [error.class.name, error.message, ascii_sink.bytesize]
        end
      RUBY

      assert_equal appended_or_refused(size, "xn--bcher-kva.example"), answer
    end

    # Appending nothing leaves the String as it is.
    define_method("test_idna_to_ascii_with_the_longest_out_with_#{name}_appends_nothing") do
      size = longest_string_size
      answer = in_long_child(<<~RUBY)
        out = #{long_string_source(size, 97, binary: false)}#{copy}
        Ferro::Idna::Idna.default.to_ascii("", out)
        [out.bytesize, out.getbyte(#{size - 1})]
      RUBY

      assert_equal [size, 97], answer
    end

    define_method("test_uts46_process_with_the_longest_sink_with_#{name}_writes_nothing") do
      size = longest_string_size
      answer = in_long_child(<<~RUBY)
        sink = #{long_string_source(size, 97, binary: false)}#{copy}
        Ferro::Idna::Uts46::Uts46.new.process("", Ferro::Idna::Uts46::AsciiDenyList::URL,
          Ferro::Idna::Uts46::Hyphens::Allow, Ferro::Idna::Uts46::ErrorPolicy::MarkErrors, ->(*) { true }, sink, nil)
        [sink.bytesize, sink.getbyte(#{size - 1})]
      RUBY

      assert_equal [size, 97], answer
    end

    # The check that a Ruby's lengths are 32 bits asks no buffer of 2**31
    # bytes or more of Ruby that it is given: one that is given costs its
    # size in memory, kept until a garbage collection.
    define_method("test_idna_to_unicode_with_the_longest_out_with_#{name}_asks_no_buffer_it_is_given") do
      size = longest_string_size
      answer = in_long_child(<<~RUBY)
        given = []
        String.singleton_class.prepend(Module.new do
          define_method(:new) do |*arguments, **options|
            super(*arguments, **options).tap { given << options[:capacity].to_i }
          end
        end)
        out = #{long_string_source(size, 97, binary: false)}#{copy}
        begin
          Ferro::Idna::Idna.default.to_unicode("xn--bcher-kva.example", out)
        rescue ArgumentError
          nil
        end
        given.max.to_i
      RUBY

      assert_operator answer, :<, 2 ** 31
    end
  end
end
