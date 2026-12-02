# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: Apache-2.0
#++

require "test_helper"

# kdl recurses once for each level of a document, with no limit, so the gem
# runs each call that recurses on a thread with a large stack, and frees a
# document without recursion (doc/contributors/design/gems/kdl.md, "Stack
# overflow"). Each test runs in a child Ruby, since an overflow ends the
# process or hangs the thread, which would end or stop the suite.
class TestStack < Minitest::Test
  include KdlSuite

  # Deeper than a Ruby thread's 1 MiB stack holds for any of the calls. A
  # Rust thread with a 1 MiB stack runs kdl 6.7.1's parse to about 160
  # levels, and its other calls to at most 10,800 (its Drop, on Linux).
  DEPTH = 12_000

  CALLS = <<~RUBY
    text = ("a {" * #{DEPTH}) + ("}" * #{DEPTH})
    document = Ferro::Kdl::KdlDocument.parse(text)
    other = Ferro::Kdl::KdlDocument.parse_v2(text)
    [document.to_s == text, document == other, document.hash == other.hash,
      document.debug.scan("KdlNode {").size]
  RUBY

  def test_a_deep_document_parses_prints_compares_and_hashes_on_the_main_thread
    assert_equal [true, true, true, DEPTH], in_child(CALLS)
  end

  def test_a_deep_document_parses_prints_compares_and_hashes_on_another_thread
    assert_equal [true, true, true, DEPTH], in_child("Thread.new { #{CALLS} }.value")
  end

  # kdl's parser also recurses once for each star, slash, and run of other
  # characters inside a block comment, so a flat document with a long
  # comment recurses 20,000 levels here, deeper than 8 MiB holds.
  def test_a_document_with_a_long_comment_parses
    printed = in_child("Ferro::Kdl::KdlDocument.parse('/*' + ('*a' * 10_000) + '*/ node').to_s.bytesize")

    assert_equal 20_009, printed
  end

  # The garbage collector frees a document on whichever thread it runs, here
  # one whose stack is a Ruby thread's.
  def test_a_deep_document_is_freed_on_another_thread
    freed = in_child(<<~RUBY)
      require "weakref"
      native = nil
      Thread.new { native = WeakRef.new(Ferro::Kdl::KdlDocument.parse(("a {" * #{DEPTH}) + ("}" * #{DEPTH})).__send__(:native)) }.join
      Thread.new { GC.start; !native.weakref_alive? }.value
    RUBY

    assert freed
  end
end
