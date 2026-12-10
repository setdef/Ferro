# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0
#++

require "test_helper"

# kdl's types are Send and Sync, nothing changes a tree that two places
# hold, and the extension keeps no Ruby value in a static, so the extension
# is marked Ractor-safe and a frozen native value is shareable
# (gems/kdl/docs/contributors/design.md, "Ractors"). Without
# rb_ext_ractor_safe, every native call from a non-main Ractor raises
# Ractor::UnsafeError.
#
# On Windows the script runs in a child process, because of the Ruby 4.0
# barrier bug that docs/contributors/design/translation.md describes ("Ruby
# 4.0's Ractor barrier on Windows"). Elsewhere it runs in this process.
class TestRactor < Minitest::Test
  include KdlSuite

  private def run_script(script)
    return in_child(script) if Gem.win_platform?

    experimental = Warning[:experimental]
    Warning[:experimental] = false
    # A fresh binding each time, so one script's locals are not another's
    # outer variables, which a Ractor's block may not touch.
    JSON.parse(JSON.generate(eval(script, Object.new.instance_eval { binding })))
  ensure
    Warning[:experimental] = experimental unless Gem.win_platform?
  end

  def test_another_ractor_parses_and_prints_a_document_and_gets_the_error
    result = run_script(<<~RUBY)
      Ractor.new do
        kdl = Ferro::Kdl
        document = kdl::KdlDocument.parse("// a\\nnode 1\\n")
        error = begin
          kdl::KdlDocument.parse("node 1.")
        rescue kdl::KdlError => failure
          failure
        end
        [document.to_s, document == kdl::KdlDocument.parse("// a\\nnode 1\\n"), error.message,
          error.diagnostics.map { |diagnostic| [diagnostic.span.begin, diagnostic.severity.to_s] }]
      end.value
    RUBY

    assert_equal ["// a\nnode 1\n", true, "Failed to parse KDL document", [[5, "Error"]]], result
  end

  def test_another_ractor_reads_a_document_as_data_and_gets_the_error
    result = run_script(<<~RUBY)
      Ractor.new do
        de = Ferro::Kdl::De
        error = begin
          de.from_str("node 1.")
        rescue de::Error => failure
          failure
        end
        [de.from_str("a 1 2\\nb x=#true"), error.message, error.span.begin, error.debug.start_with?("Error {")]
      end.value
    RUBY

    assert_equal [{ "a" => [1, 2], "b" => { "x" => true } }, "Failed to parse KDL document", 5, true], result
  end

  def test_another_ractor_writes_data_as_kdl_and_gets_the_error
    result = run_script(<<~RUBY)
      Ractor.new do
        se = Ferro::Kdl::Se
        error = begin
          se.to_string({ nil => 1 })
        rescue se::Error => failure
          failure
        end
        document = se.to_document({ "b" => { "x" => true } })
        [se.to_string({ "a" => [1, 2] }), document.to_s, document.frozen?, error.message, error.debug]
      end.value
    RUBY

    assert_equal [
      "a 1 2\n",
      "b{\nx #true\n}\n",
      false,
      "None cannot be used as a KDL node name",
      'Error { msg: "None cannot be used as a KDL node name" }',
], result
  end

  # A type is Ruby's values and a Data class, which another Ractor reads,
  # and the gem's walk of a typed value reads only shareable constants.
  def test_another_ractor_reads_and_writes_a_value_of_a_type
    result = run_script(<<~RUBY)
      Object.const_set(:RactorPoint, Data.define(:x, :y)) unless Object.const_defined?(:RactorPoint)
      Ractor.new do
        kdl = Ferro::Kdl
        type = [:struct, RactorPoint, { x: :i32, y: [:enum, "Axis", { Up: :unit, Left: [:newtype, :u8] }] }]
        read = kdl::De.from_str(type, "x 1\ny { Left 2; }")
        [read.x, read.y, kdl::Se.to_string(type, RactorPoint.new(x: 3, y: :Up))]
      end.value
    RUBY

    assert_equal [1, { "Left" => 2 }, "x 3\ny Up\n"], result
  end

  # A struct's class makes it from values that must stay where the
  # collector finds them while it allocates. Registering them with the
  # collector edits a list that Ruby 4.0 keeps for the whole VM without a
  # lock, so Ractors reading structs at once corrupted it, and the next
  # collection crashed while it marked the list. The reads run in a child,
  # since the fault ends the process.
  def test_ractors_read_structs_at_once
    sums = in_child(<<~RUBY)
      Point = Data.define(:x, :y)
      type = Ractor.make_shareable([:struct, Point, { x: :i32, y: :i32 }])
      4.times.map do
        Ractor.new(type) do |described|
          10_000.times.sum { Ferro::Kdl::De.from_str(described, "x 1\\ny 2\\n").x }
        end
      end.map(&:value)
    RUBY

    assert_equal [10_000] * 4, sums
  end

  # An unfrozen document is the sender's own, so another Ractor gets a copy of
  # it, whose native value shares the tree until either side changes it.
  def test_a_document_sent_to_another_ractor_is_copied_and_reads_alike
    result = run_script(<<~RUBY)
      document = Ferro::Kdl::KdlDocument.parse("node 1\\n")
      copy = Ractor.new(document) { |sent| [sent.object_id, sent.to_s, sent == Ferro::Kdl::KdlDocument.parse("node 1\\n")] }.value
      [copy[0] == document.object_id, copy[1], copy[2], Ractor.shareable?(document)]
    RUBY

    assert_equal [false, "node 1\n", true, false], result
  end

  # A document the sender can change is copied for the receiver, so a
  # change on either side stays there, and no tree is changed under
  # another Ractor (gems/kdl/docs/contributors/design.md, "Ractors").
  def test_a_changed_document_sent_to_another_ractor_changes_apart
    result = run_script(<<~RUBY)
      document = Ferro::Kdl::KdlDocument.parse("a { b }\\n")
      document.set_span(3)
      receiver = Ractor.new(document) do |sent|
        before = sent.to_s
        sent.autoformat
        Ractor.receive
        [before, sent.to_s, sent.span.begin]
      end
      document.clear_format_recursive
      receiver.send(:go)
      [*receiver.value, document.to_s]
    RUBY

    assert_equal ["a { b }\n", "a {\n    b\n}\n", 3, "a {\n    b}"], result
  end

  # A node sent while it lends a place to a block is copied as it is, and
  # the copy lends nothing: the other Ractor changes it, and the sender's
  # block stores its copy into the sender's node alone.
  def test_a_node_sent_while_its_block_runs_is_a_copy_that_lends_nothing
    result = run_script(<<~RUBY)
      node = Ferro::Kdl::KdlNode.parse("a 1")
      sent = node.entries_mut do |entries|
        entries.clear
        Ractor.new(node) do |copy|
          copy.set_name("b")
          copy.to_s
        end.value
      end
      [sent, node.to_s]
    RUBY

    assert_equal ["b 1", "a"], result
  end

  def test_a_shareable_document_crosses_to_another_ractor_by_reference
    result = run_script(<<~RUBY)
      document = Ractor.make_shareable(Ferro::Kdl::KdlDocument.parse("node 1\\n"))
      same = Ractor.new(document) { |sent| [sent.object_id, sent.to_s] }.value
      [Ractor.shareable?(document), same[0] == document.object_id, same[1]]
    RUBY

    assert_equal [true, true, "node 1\n"], result
  end

  # What a reader answers is frozen deeply, so it is shareable, and another
  # Ractor gets the object itself.
  def test_what_a_reader_answers_crosses_to_another_ractor_by_reference
    result = run_script(<<~RUBY)
      document = Ferro::Kdl::KdlDocument.parse("(t)a 1 {\\n  b\\n}\\n")
      node = document.nodes.first
      snapshots = [document.nodes, node, node.name, node.ty, node.children, node.format, document.format]
      same = Ractor.new(snapshots) { |sent| [sent.map(&:object_id), sent[1].to_s] }.value
      [snapshots.all? { |snapshot| Ractor.shareable?(snapshot) }, same[0] == snapshots.map(&:object_id), same[1]]
    RUBY

    assert_equal [true, true, "(t)a 1 {\n  b\n}\n"], result
  end

  def test_a_node_parsed_alone_is_copied_to_another_ractor
    result = run_script(<<~RUBY)
      node = Ferro::Kdl::KdlNode.parse("a 1")
      copy = Ractor.new(node) { |sent| [sent.object_id, sent.to_s, sent == Ferro::Kdl::KdlNode.parse("a 1")] }.value
      [copy[0] == node.object_id, copy[1], copy[2]]
    RUBY

    assert_equal [false, "a 1", true], result
  end

  # The crate's iterator types are not Clone, so another Ractor is refused
  # one, as the translation table's rows for a value without Clone have it,
  # a mutable one while its block runs included, which goes on lending.
  def test_another_ractor_is_refused_an_iterator
    result = run_script(<<~RUBY)
      def sent(iter)
        Ractor.new(iter) { |copy| copy.to_a.size }.value
        "sent"
      rescue TypeError, Ractor::Error
        "refused"
      end
      node = Ferro::Kdl::KdlNode.parse("a 1 { b; }")
      lent = node.iter_mut { |iter| [sent(iter), iter.next.value.as_integer] }
      children = node.iter_children_mut { |iter| [sent(iter), iter.next.name.value] }
      [node.iter, node.iter_children].map { |iter| sent(iter) } + lent + children
    RUBY

    assert_equal ["refused", "refused", "refused", 1, "refused", "b"], result
  end

  def test_another_ractor_prints_the_debug_text_of_an_error_and_a_diagnostic
    result = run_script(<<~RUBY)
      error = begin
        Ferro::Kdl::KdlDocument.parse("foo 1.")
      rescue Ferro::Kdl::KdlError => failure
        failure
      end
      Ractor.new(error) { |sent| [sent.debug, sent.diagnostics.first.debug] }.value
    RUBY

    assert_equal 2, result.size
    assert_equal result[0], "KdlError { input: \"foo 1.\", diagnostics: [#{result[1]}] }"
    assert_includes result[1], "SourceSpan { offset: SourceOffset(4), length: 2 }"
  end
end
