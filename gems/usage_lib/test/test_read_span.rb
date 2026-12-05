# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"

# miette's `SourceCode` on usage-lib's `NamedSource<String>` (usage-lib 7.5.0
# src/miette.rs:79-98), which reads what miette's impl for `String` reads
# (miette 7.6.0 src/source_impls.rs:8-93) and reports the source's name.
class TestReadSpan < Minitest::Test
  include UsageSuite

  M = U::Miette
  USIZE_MAX = (2 ** 64) - 1

  OUT_OF_BOUNDS = "The given offset is outside the bounds of its Source"

  private def read(text, span, before = 0, after = 0)
    M::NamedSource.new("n", text).read_span(span, before, after)
  end

  # What a read answers, as miette's `SpanContents` methods do, for a source
  # named `n`: the contents are `data`, `span` is a Range of byte offsets,
  # and `language` is nil, since usage-lib never sets one.
  private def contents(data, span, line:, column:, line_count:)
    { data: data.b, span:, name: "n", line:, column:, line_count:, language: nil }
  end

  # SPDX-SnippetBegin
  # SPDX-SnippetCopyrightText: Kat Marchán
  # SPDX-License-Identifier: Apache-2.0
  # SPDX-SnippetComment: the tests of miette 7.6.0's impl for String,
  #   src/source_impls.rs:200-296, which usage-lib's impl reads through, with
  #   the name and the other answers of what it reads, found by running
  #   the crate

  def test_basic
    assert_equal contents("foo\n", 0...4, line: 0, column: 0, line_count: 1), read("foo\n", [0, 4])
  end

  def test_shifted
    assert_equal contents("foobar", 0...6, line: 0, column: 0, line_count: 0), read("foobar", [3, 3], 1, 1)
  end

  def test_middle
    assert_equal contents("bar\n", 4...8, line: 1, column: 0, line_count: 2), read("foo\nbar\nbaz\n", [4, 4])
  end

  def test_middle_of_line
    assert_equal contents("bar\n", 7...11, line: 1, column: 3, line_count: 2), read("foo\nbarbar\nbaz\n", [7, 4])
  end

  def test_with_crlf
    assert_equal contents("bar\r\n", 5...10, line: 1, column: 0, line_count: 2), read("foo\r\nbar\r\nbaz\r\n", [5, 5])
  end

  def test_with_context
    assert_equal contents("foo\nbar\nbaz\n", 4...16, line: 1, column: 0, line_count: 4),
      read("xxx\nfoo\nbar\nbaz\n\nyyy\n", [8, 3], 1, 1)
  end

  def test_multiline_with_context
    assert_equal contents("\nfoo\nbar\nbaz\n\n", 8...22, line: 2, column: 0, line_count: 7),
      read("aaa\nxxx\n\nfoo\nbar\nbaz\n\nyyy\nbbb\n", [9, 11], 1, 1)
  end

  def test_multiline_with_context_line_start
    assert_equal contents("one\ntwo\n\n", 0...9, line: 0, column: 0, line_count: 3),
      read("one\ntwo\n\nthree\nfour\nfive\n\nsix\nseven\n", [2, 0], 2, 2)
  end

  # SPDX-SnippetEnd

  # The name is the source's own, in what each read answers.
  # The example on `read_span`'s signature.
  def test_the_documented_example
    source = M::NamedSource.new("deploy.usage.kdl", %(bin "deploy"\nflag "--env <env>" colour="red"\n))
    read = source.read_span(32...44, 0, 0)

    assert_equal %(colour="red").b, read[:data]
    assert_equal ["deploy.usage.kdl", 1, 19], read.values_at(:name, :line, :column)
    assert_equal %(bin "deploy"\nflag "--env <env>" colour="red").b, source.read_span(32...44, 1, 0)[:data]
    assert_equal 0...44, source.read_span(32...44, 1, 0)[:span]
    assert_equal OUT_OF_BOUNDS, assert_raises(IndexError) { source.read_span(60...64, 0, 0) }.message
    error = assert_raises(TypeError) { source.read_span(M::SourceSpan.from([32, 12]), 0, 0) }

    assert_equal "no implicit conversion of Ferro::UsageLib::Miette::SourceSpan into SourceSpan", error.message
  end

  # What a Ruby caller does with an error: the source and the span it marks,
  # and the lines around them.
  def test_it_reads_the_source_and_the_label_of_an_error
    error = assert_raises(U::Error::UsageErr::InvalidInput) { U::Spec.from_str(%(bin "deploy"\nflg "-v"\n)) }
    label = error.labels.first
    read = error.source_code.read_span(label[:span], 1, 1)

    assert_equal "flg".b, error.source_code.read_span(label[:span], 0, 0)[:data]
    assert_equal %(bin "deploy"\nflg "-v"\n).b, read[:data]
    assert_equal error.source_code.name, read[:name]
  end

  def test_the_contents_report_the_name_of_the_source
    answer = M::NamedSource.new("deploy.usage.kdl", %(bin "deploy"\n)).read_span([0, 3], 0, 0)

    assert_equal "deploy.usage.kdl", answer[:name]
    assert_predicate answer[:name], :frozen?
    assert_equal Encoding::UTF_8, answer[:name].encoding
  end

  def test_an_answer_has_one_key_for_each_method_of_miettes_span_contents
    assert_equal %i[data span name line column line_count language], read("foo", [0, 1]).keys
  end

  # `language` is `SpanContents`' default, `None`, which usage-lib's
  # `MietteSpanContents::new_named` keeps.
  def test_the_language_is_nil
    assert_nil read("foo", [0, 1])[:language]
  end

  # The data is `&[u8]`, and a span can begin or end inside a character, so
  # it is binary, as the translation table has `&[u8]`, and not a String
  # that may not be valid UTF-8.
  def test_the_data_is_a_frozen_binary_string
    answer = read("café\n", [0, 6])

    assert_equal Encoding::BINARY, answer[:data].encoding
    assert_predicate answer[:data], :frozen?
    assert_equal "café\n".b, answer[:data]
    assert_equal "café\n", answer[:data].dup.force_encoding(Encoding::UTF_8)
  end

  # miette counts bytes, so a span inside a character reads that byte.
  def test_a_span_inside_a_character_reads_part_of_it
    answer = read("é", [1, 1])

    assert_equal "\xA9".b, answer[:data]
    refute_predicate answer[:data].dup.force_encoding(Encoding::UTF_8), :valid_encoding?
    assert_equal 1...2, answer[:span]
    assert_equal 1, answer[:column]
  end

  def test_each_call_makes_a_new_hash
    source = M::NamedSource.new("n", "foo")

    refute_same source.read_span([0, 1], 0, 0), source.read_span([0, 1], 0, 0)
    refute_predicate source.read_span([0, 1], 0, 0), :frozen?
  end

  def test_a_source_that_has_no_text_reads_nothing
    assert_equal contents("", 0...0, line: 0, column: 0, line_count: 0), read("", [0, 0])
  end

  # A span as miette converts one into a `SourceSpan` (miette 7.6.0
  # src/protocol.rs:585-640), as ferro-kdl takes one for `set_span`.
  def test_a_span_is_a_pair_a_range_or_an_offset
    pair = read("foo\nbar\n", [4, 3])

    assert_equal pair, read("foo\nbar\n", 4...7)
    assert_equal pair, read("foo\nbar\n", 4..6)
    assert_equal read("foo\nbar\n", [4, 0]), read("foo\nbar\n", 4)
    assert_equal 4...7, pair[:span]
  end

  def test_a_range_that_runs_backwards_is_empty
    assert_equal read("foo\nbar\n", [5, 0]), read("foo\nbar\n", 5...2)
    assert_equal read("foo\nbar\n", [5, 0]), read("foo\nbar\n", 5..2)
  end

  def test_a_span_takes_what_a_usize_holds
    assert_equal read("foo", [1, 1]), read("foo", [1.0, 1.0])
    assert_equal read("foo", [1, 1]), read("foo", 1...2)
    assert_raises(RangeError) { read("foo", [-1, 1]) }
    assert_raises(RangeError) { read("foo", [0, -1]) }
    assert_raises(RangeError) { read("foo", -1) }
    assert_raises(RangeError) { read("foo", 0...(USIZE_MAX + 1)) }
    assert_raises(RangeError) { read("foo", [USIZE_MAX + 1, 0]) }
  end

  def test_a_span_of_another_class_raises_type_error
    ["1", nil, :a, 1.5r, Object.new].each do |span|
      error = assert_raises(TypeError, span.inspect) { read("foo", span) }

      assert_match(/\Ano implicit conversion of .* into SourceSpan\z/, error.message)
    end
    assert_raises(TypeError) { read("foo", M::SourceSpan.from([0, 1])) }
    assert_raises(TypeError) { read("foo", 1..) }
    assert_raises(TypeError) { read("foo", ..1) }
    assert_raises(TypeError) { read("foo", ["a", 1]) }
    assert_raises(TypeError) { read("foo", "a".."b") }
  end

  def test_a_pair_has_two_items
    [[], [1], [1, 2, 3]].each do |span|
      error = assert_raises(ArgumentError, span.inspect) { read("foo", span) }

      assert_equal "a span as an Array takes an offset and a length, not #{span.size} items", error.message
    end
  end

  def test_the_counts_of_lines_take_what_a_usize_holds
    assert_equal read("a\nb\nc\n", [2, 1], USIZE_MAX, USIZE_MAX), read("a\nb\nc\n", [2, 1], 99, 99)
    assert_equal contents("a\nb\nc", 0...5, line: 0, column: 0, line_count: 2), read("a\nb\nc", [0, 0], 0, USIZE_MAX)
    assert_raises(RangeError) { read("foo", [0, 1], -1, 0) }
    assert_raises(RangeError) { read("foo", [0, 1], 0, -1) }
    assert_raises(RangeError) { read("foo", [0, 1], USIZE_MAX + 1, 0) }
    assert_raises(RangeError) { read("foo", [0, 1], 0, USIZE_MAX + 1) }
    assert_raises(TypeError) { read("foo", [0, 1], "1", 0) }
    assert_raises(TypeError) { read("foo", [0, 1], 0, nil) }
  end

  def test_the_context_lines_change_what_is_read
    text = "aaa\nbbb\nccc\nddd\neee\n"

    assert_equal "ccc".b, read(text, [8, 3])[:data]
    assert_equal "bbb\nccc\nddd\n".b, read(text, [8, 3], 1, 1)[:data]
    assert_equal "bbb\nccc".b, read(text, [8, 3], 1, 0)[:data]
    assert_equal "ccc\nddd\n".b, read(text, [8, 3], 0, 1)[:data]
    assert_equal text.b, read(text, [8, 3], 9, 9)[:data]
  end

  # miette answers `OutOfBounds` for a span that reaches past the text
  # (src/source_impls.rs:76-91), whose `Display` text is
  # src/error.rs:23-32. Ruby's class for an offset outside a string is
  # `IndexError`, as `String#bytesplice` raises it.
  def test_a_span_past_the_end_raises_index_error_with_the_crates_text
    [[4, 1], [5, 0], [USIZE_MAX, 0], [1, USIZE_MAX - 1], [0, 5], [USIZE_MAX - 1, 1]].each do |span|
      error = assert_raises(IndexError, span.inspect) { read("foo", span) }

      assert_equal OUT_OF_BOUNDS, error.message
    end
  end

  def test_the_end_of_the_text_is_inside_it
    assert_equal contents("", 3...3, line: 0, column: 3, line_count: 0), read("foo", [3, 0])
    assert_equal contents("o", 2...3, line: 0, column: 2, line_count: 0), read("foo", [2, 1])
  end

  # The input miette's impl panics on: a span with no length one byte past
  # the end, with no line before it kept, which slices the text from past its
  # end (src/source_impls.rs:78-84). It is refused first with the error miette
  # answers for the span that is two bytes past (`OutOfBounds`), and with a
  # line before it kept, which miette answers, it is read.
  def test_the_span_that_panics_miettes_impl_is_refused_first
    ["foo", "", "a\r\n", "a\n"].each do |text|
      error = assert_raises(IndexError, text.inspect) { read(text, [text.bytesize + 1, 0]) }

      assert_equal OUT_OF_BOUNDS, error.message
      assert_equal OUT_OF_BOUNDS, assert_raises(IndexError) { read(text, [text.bytesize + 2, 0]) }.message
      assert_equal text.b, read(text, [text.bytesize + 1, 0], 1, 0)[:data], text.inspect
    end
  end

  def test_the_span_one_past_the_end_with_a_length_was_already_out_of_bounds
    assert_equal OUT_OF_BOUNDS, assert_raises(IndexError) { read("foo", [4, 1]) }.message
  end

  # The input that overflows miette's arithmetic, which is `offset + len`
  # (src/source_impls.rs:23, :46, :73, :78): a span whose end a usize cannot hold,
  # which reaches past the end of any text.
  def test_a_span_whose_end_overflows_is_refused_first_as_out_of_bounds
    [[USIZE_MAX, 2], [1, USIZE_MAX], [2, USIZE_MAX], [USIZE_MAX, USIZE_MAX], [USIZE_MAX, 1]].each do |span|
      [[0, 0], [1, 1], [USIZE_MAX, USIZE_MAX]].each do |before, after|
        error = assert_raises(IndexError, [span, before, after].inspect) { read("foo\nbar", span, before, after) }

        assert_equal OUT_OF_BOUNDS, error.message
      end
    end
  end

  # miette's `RangeInclusive<usize>` conversion panics for `0..=usize::MAX`,
  # whose length does not fit a usize (src/protocol.rs:621-623), which
  # ferro-kdl refuses first with RangeError and the panic's text.
  def test_a_range_over_every_usize_is_refused_first_with_the_panics_text
    error = assert_raises(RangeError) { read("foo", 0..USIZE_MAX) }

    assert_equal "length of inclusive range should fit in a usize", error.message
    assert_equal read("foo", [0, 1]), read("foo", 0...1)
    assert_equal OUT_OF_BOUNDS, assert_raises(IndexError) { read("foo", 1..USIZE_MAX) }.message
    assert_equal OUT_OF_BOUNDS, assert_raises(IndexError) { read("foo", 0...USIZE_MAX) }.message
  end

  # `IoError` is the other variant of miette's error, and a `String` never
  # makes one, so the Ruby that raises it is read from what the native layer
  # would send for it.
  def test_an_io_error_raises_the_class_an_io_error_does_elsewhere
    error = U.const_get(:Arguments).read_span_error(:io, 2, "No such file or directory (os error 2)")

    if Gem.win_platform?
      assert_instance_of IOError, error
      assert_equal "No such file or directory (os error 2)", error.message
    else
      assert_instance_of Errno::ENOENT, error
    end
    other = U.const_get(:Arguments).read_span_error(:io, nil, "halt and catch fire")

    assert_instance_of IOError, other
    assert_equal "halt and catch fire", other.message
  end

  def test_an_out_of_bounds_error_is_an_index_error
    error = U.const_get(:Arguments).read_span_error(:out_of_bounds, nil, OUT_OF_BOUNDS)

    assert_instance_of IndexError, error
    assert_equal OUT_OF_BOUNDS, error.message
  end

  def test_the_read_is_the_same_in_each_ractor_and_here
    result = run_ractor_script(<<~RUBY)
      source = Ferro::UsageLib::Miette::NamedSource.new("n", "foo\\nbar\\nbaz\\n")
      reads = 2.times.map { Ractor.new(source) { |shared| shared.read_span([4, 3], 1, 1)[:data].bytes } }.map(&:value)
      [reads, source.read_span([4, 3], 1, 1)[:data].bytes]
    RUBY

    expected = "foo\nbar\nbaz\n".bytes

    assert_equal [[expected] * 2, expected], result
  end
end
