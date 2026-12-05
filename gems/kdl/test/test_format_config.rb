# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: Apache-2.0
#++

require "test_helper"

# FormatConfig and FormatConfigBuilder, and the autoformat_config methods
# that take one (kdl 6.7.1 src/fmt.rs:3-112, src/document.rs:253, and
# src/node.rs:277; gems/kdl/docs/contributors/design.md, "Formatting
# configuration").
class TestFormatConfig < Minitest::Test
  include KdlSuite

  FormatConfig = Ferro::Kdl::FormatConfig
  FormatConfigBuilder = Ferro::Kdl::FormatConfigBuilder
  KdlNode = Ferro::Kdl::KdlNode

  USIZE_MAX = (2 ** 64) - 1

  # What kdl panics with, in a build that checks overflow, for the
  # `indent_level + 1` of a node with children at the largest level
  # (src/node.rs:319). A Rust test drives the real panic and pins it.
  ADD_OVERFLOW = "attempt to add with overflow"

  class NamedConfig < FormatConfig; end
  class NamedBuilder < FormatConfigBuilder; end

  #--
  # SPDX-SnippetBegin
  # SPDX-License-Identifier: Apache-2.0
  # SPDX-SnippetCopyrightText: 2020 Kat Marchán
  # SPDX-SnippetComment: the builder test of kdl 6.7.1 src/fmt.rs:157-174
  #   and the simple_autoformat_two_spaces and
  #   simple_autoformat_single_tabs tests of src/document.rs:841-875, ported
  #++

  def test_the_crates_builder_test
    built = FormatConfig.builder
      .indent_level(12)
      .indent(" \t")
      .no_comments(true)
      .build

    assert_equal 12, built.indent_level
    assert_equal " \t", built.indent
    assert built.no_comments
    refute built.entry_autoformate_keep
  end

  def test_the_crates_autoformat_with_two_spaces
    document = KdlDocument.parse("a { b { c { }; }; }")
    config = FormatConfig.default
    config.indent = "  "

    assert_nil document.autoformat_config(config)
    assert_equal "a {\n  b {\n    c {\n\n    }\n  }\n}\n", document.to_s
  end

  def test_the_crates_autoformat_with_single_tabs
    document = KdlDocument.parse("a { b { c { }; }; }")
    config = FormatConfig.default
    config.indent = "\t"
    document.autoformat_config(config)

    assert_equal "a {\n\tb {\n\t\tc {\n\n\t\t}\n\t}\n}\n", document.to_s
  end

  #--
  # SPDX-SnippetEnd
  #++

  def test_the_default_is_what_the_crate_documents
    config = FormatConfig.default

    assert_equal 0, config.indent_level
    assert_equal "    ", config.indent
    refute config.no_comments
    refute config.entry_autoformate_keep
    refute_predicate config, :frozen?
    assert_equal "FormatConfig { indent_level: 0, indent: \"    \", no_comments: false, entry_autoformate_keep: false }",
      config.debug
  end

  def test_a_builder_builds_the_default_when_nothing_is_set
    assert_equal FormatConfig.default.debug, FormatConfig.builder.build.debug
    assert_equal FormatConfig.default.debug, FormatConfigBuilder.new.build.debug
    assert_equal FormatConfig.default.debug, FormatConfigBuilder.default.build.debug
  end

  def test_each_field_has_a_reader_and_a_writer
    config = FormatConfig.default
    config.indent_level = 3
    config.indent = "\t"
    config.no_comments = true
    config.entry_autoformate_keep = true

    assert_equal [3, "\t", true, true],
      [config.indent_level, config.indent, config.no_comments, config.entry_autoformate_keep]
    assert_equal "FormatConfig { indent_level: 3, indent: \"\\t\", no_comments: true, entry_autoformate_keep: true }",
      config.debug
    config.indent_level = 0
    config.no_comments = false

    assert_equal [0, "\t", false, true],
      [config.indent_level, config.indent, config.no_comments, config.entry_autoformate_keep]
  end

  def test_a_writer_answers_what_it_was_given_as_an_assignment_does
    config = FormatConfig.default

    assert_equal 4, (config.indent_level = 4)
  end

  def test_a_writer_takes_the_fields_own_type_and_stores_nothing_otherwise
    config = FormatConfig.default
    [
      [:indent_level=, "1", TypeError],
      [:indent_level=, 1.5, TypeError],
      [:indent_level=, nil, TypeError],
      [:indent_level=, -1, RangeError],
      [:indent_level=, USIZE_MAX + 1, RangeError],
      [:indent=, 1, TypeError],
      [:indent=, nil, TypeError],
      [:indent=, :a, TypeError],
      [:no_comments=, nil, TypeError],
      [:no_comments=, 1, TypeError],
      [:no_comments=, "true", TypeError],
      [:entry_autoformate_keep=, nil, TypeError],
      [:entry_autoformate_keep=, 0, TypeError],
    ].each do |writer, value, error|
      assert_raises(error, "#{writer} #{value.inspect}") { config.public_send(writer, value) }
    end

    assert_equal FormatConfig.default.debug, config.debug
    config.indent_level = USIZE_MAX

    assert_equal USIZE_MAX, config.indent_level
    assert_raises(EncodingError) { config.indent = "\xFF" }
  end

  def test_a_config_is_not_clone_so_it_does_not_copy_and_equals_only_itself
    config = FormatConfig.default
    other = FormatConfig.default

    [:dup, :clone].each do |copy|
      error = assert_raises(TypeError, copy.to_s) { config.public_send(copy) }

      assert_equal "can't copy Ferro::Kdl::FormatConfig: kdl's FormatConfig is not Clone", error.message
    end
    [true, false, nil].each do |freeze|
      assert_raises(TypeError, freeze.inspect) { config.clone(freeze:) }
    end
    assert_equal config, config
    refute_equal config, other
    refute config.eql?(other)
    refute_equal config.hash, other.hash
    assert_equal config.hash, config.hash
  end

  def test_a_frozen_config_refuses_every_writer
    config = FormatConfig.default.freeze

    assert_predicate config, :frozen?
    [[:indent_level=, 1], [:indent=, "  "], [:no_comments=, true], [:entry_autoformate_keep=, true]].each do |writer, value|
      assert_raises(FrozenError, writer.to_s) { config.public_send(writer, value) }
    end
    assert_equal 0, config.indent_level
  end

  def test_what_makes_a_config_answers_an_instance_of_the_receiver
    [NamedConfig, Class.new(FormatConfig)].each do |subclass|
      config = subclass.default

      assert_instance_of subclass, config
      refute_predicate config, :frozen?
      assert_equal "    ", config.indent
    end
    assert_instance_of FormatConfig, FormatConfig.default
  end

  def test_the_crate_has_no_new_for_a_config
    assert_raises(NoMethodError) { FormatConfig.new }
    assert_raises(NoMethodError) { FormatConfig.allocate }
    assert_instance_of FormatConfigBuilder, NamedConfig.builder
  end

  def test_what_makes_a_builder_answers_an_instance_of_the_receiver
    [NamedBuilder, Class.new(FormatConfigBuilder)].each do |subclass|
      [subclass.new, subclass.default].each do |builder|
        assert_instance_of subclass, builder
        refute_predicate builder, :frozen?
        assert_instance_of FormatConfig, builder.build
      end
    end
    assert_instance_of FormatConfigBuilder, FormatConfigBuilder.new
    assert_instance_of FormatConfigBuilder, FormatConfigBuilder.default
    assert_raises(NoMethodError) { FormatConfigBuilder.allocate }
  end

  def test_a_builder_takes_no_argument_to_make
    assert_raises(ArgumentError) { FormatConfigBuilder.new(1) }
    assert_raises(ArgumentError) { FormatConfigBuilder.default(1) }
    assert_raises(ArgumentError) { FormatConfig.default(1) }
    assert_raises(ArgumentError) { FormatConfig.builder(1) }
  end

  def test_each_builder_method_changes_the_builder_and_answers_it
    builder = FormatConfigBuilder.new
    [
      [:indent_level, 2],
      [:maybe_indent_level, 3],
      [:indent, "  "],
      [:maybe_indent, "\t"],
      [:no_comments, true],
      [:maybe_no_comments, false],
    ].each do |method, value|
      assert_same builder, builder.public_send(method, value), method.to_s
    end
    config = builder.build

    assert_equal [3, "\t", false, false],
      [config.indent_level, config.indent, config.no_comments, config.entry_autoformate_keep]
  end

  def test_a_setter_can_be_repeated_and_the_last_one_wins
    config = FormatConfigBuilder.new.indent_level(1).indent_level(5).indent("a").indent("b")
      .no_comments(true).no_comments(false).build

    assert_equal [5, "b", false], [config.indent_level, config.indent, config.no_comments]
  end

  def test_a_maybe_method_keeps_what_was_set_when_it_is_given_nil
    builder = FormatConfigBuilder.new.indent_level(7).indent("\t").no_comments(true)
    builder.maybe_indent_level(nil).maybe_indent(nil).maybe_no_comments(nil)
    config = builder.build

    assert_equal [7, "\t", true], [config.indent_level, config.indent, config.no_comments]
    default = FormatConfigBuilder.new.maybe_indent_level(nil).maybe_indent(nil).maybe_no_comments(nil).build

    assert_equal FormatConfig.default.debug, default.debug
  end

  def test_a_maybe_method_sets_what_it_is_given
    config = FormatConfigBuilder.new.maybe_indent_level(0).maybe_indent("").maybe_no_comments(false).build

    assert_equal [0, "", false], [config.indent_level, config.indent, config.no_comments]
  end

  def test_a_builder_method_takes_the_parameters_type_and_changes_nothing_otherwise
    [
      [:indent_level, "1", TypeError],
      [:indent_level, nil, TypeError],
      [:indent_level, -1, RangeError],
      [:maybe_indent_level, "1", TypeError],
      [:maybe_indent_level, -1, RangeError],
      [:indent, 1, TypeError],
      [:indent, nil, TypeError],
      [:maybe_indent, 1, TypeError],
      [:no_comments, nil, TypeError],
      [:no_comments, 1, TypeError],
      [:maybe_no_comments, 1, TypeError],
    ].each do |method, value, error|
      builder = FormatConfigBuilder.new

      assert_raises(error, "#{method} #{value.inspect}") { builder.public_send(method, value) }
      assert_equal FormatConfig.default.debug, builder.build.debug, "#{method} #{value.inspect} changed the builder"
    end
  end

  def test_a_builder_takes_one_argument_per_method
    [:indent_level, :maybe_indent_level, :indent, :maybe_indent, :no_comments, :maybe_no_comments].each do |method|
      assert_raises(ArgumentError, method.to_s) { FormatConfigBuilder.new.public_send(method) }
      assert_raises(ArgumentError, method.to_s) { FormatConfigBuilder.new.public_send(method, nil, nil) }
    end
    assert_raises(ArgumentError) { FormatConfigBuilder.new.build(1) }
  end

  def test_a_builder_has_no_setter_for_entry_autoformate_keep
    refute_respond_to FormatConfigBuilder.new, :entry_autoformate_keep
    refute_respond_to FormatConfigBuilder.new, :maybe_entry_autoformate_keep
  end

  def test_a_built_config_is_the_callers_and_independent_of_the_builder
    builder = FormatConfigBuilder.new.indent_level(2)
    config = builder.build
    config.indent_level = 9

    assert_equal 9, config.indent_level
    refute_predicate config, :frozen?
  end

  def test_build_uses_the_builder_up
    builder = FormatConfigBuilder.new
    builder.build
    [
      [:indent_level, 1],
      [:maybe_indent_level, 1],
      [:indent, "a"],
      [:maybe_indent, "a"],
      [:no_comments, true],
      [:maybe_no_comments, true],
      [:build],
      [:debug],
    ].each do |method, *arguments|
      error = assert_raises(IOError, method.to_s) { builder.public_send(method, *arguments) }

      assert_equal "Ferro::Kdl::FormatConfigBuilder consumed by build", error.message
    end
  end

  def test_a_builder_that_fails_to_build_is_not_used_up
    builder = FormatConfigBuilder.new
    assert_raises(TypeError) { builder.indent(1) }

    assert_instance_of FormatConfig, builder.build
  end

  def test_a_frozen_builder_is_not_used_up_and_refuses_changes
    builder = FormatConfigBuilder.new.indent_level(2).freeze

    2.times { assert_equal 2, builder.build.indent_level }
    [
      [:indent_level, 1],
      [:maybe_indent_level, 1],
      [:indent, "a"],
      [:maybe_indent, "a"],
      [:no_comments, true],
      [:maybe_no_comments, true],
    ].each do |method, value|
      assert_raises(FrozenError, method.to_s) { builder.public_send(method, value) }
    end
    assert_equal 2, builder.build.indent_level
  end

  def test_a_builders_debug_is_the_crates
    assert_equal "FormatConfigBuilder(FormatConfig { indent_level: 0, indent: \"    \", no_comments: false, " \
      "entry_autoformate_keep: false })", FormatConfigBuilder.new.debug
    assert_equal "FormatConfigBuilder(FormatConfig { indent_level: 2, indent: \"\\t\", no_comments: true, " \
      "entry_autoformate_keep: false })", FormatConfig.builder.indent_level(2).indent("\t").no_comments(true).debug
    assert_equal FormatConfigBuilder.new.debug, FormatConfigBuilder.default.debug
  end

  def test_a_builder_is_not_clone_so_it_does_not_copy_and_equals_only_itself
    builder = FormatConfigBuilder.new

    [:dup, :clone].each do |copy|
      error = assert_raises(TypeError, copy.to_s) { builder.public_send(copy) }

      assert_equal "can't copy Ferro::Kdl::FormatConfigBuilder: kdl's FormatConfigBuilder is not Clone", error.message
    end
    assert_equal builder, builder
    refute_equal builder, FormatConfigBuilder.new
    refute builder.eql?(FormatConfigBuilder.new)
  end

  # autoformat_config

  def test_a_document_formats_by_its_config
    document = KdlDocument.parse("a { b }\n")
    config = FormatConfigBuilder.new.indent_level(1).indent("  ").build

    assert_nil document.autoformat_config(config)
    # The document's own leading text is indented as well as its node's.
    assert_equal "    a {\n    b\n  }\n", document.to_s
  end

  def test_a_node_formats_by_its_config
    node = KdlNode.parse("a { b }")
    config = FormatConfigBuilder.new.indent_level(2).indent("  ").build

    assert_nil node.autoformat_config(config)
    assert_equal "    a {\n      b\n    }\n", node.to_s
  end

  def test_the_default_config_formats_as_autoformat_does
    text = "// c\na   1 k=0x10 { b  // d\n }\n"
    plain = KdlDocument.parse(text)
    plain.autoformat
    configured = KdlDocument.parse(text)
    configured.autoformat_config(FormatConfig.default)

    assert_equal plain.to_s, configured.to_s
    node = KdlNode.parse(text.lines.last(2).join)
    node.autoformat
    configured_node = KdlNode.parse(text.lines.last(2).join)
    configured_node.autoformat_config(FormatConfig.default)

    assert_equal node.to_s, configured_node.to_s
  end

  def test_no_comments_removes_comments_as_autoformat_no_comments_does
    text = "// a comment\na {\n// another\n b }\n"
    plain = KdlDocument.parse(text)
    plain.autoformat_no_comments
    configured = KdlDocument.parse(text)
    configured.autoformat_config(FormatConfigBuilder.new.no_comments(true).build)

    assert_equal plain.to_s, configured.to_s
    refute_includes configured.to_s, "//"
    kept = KdlDocument.parse(text)
    kept.autoformat_config(FormatConfig.default)

    assert_includes kept.to_s, "// a comment"
  end

  def test_entry_autoformate_keep_keeps_each_entrys_format
    text = "a 0x10 k=0xff\n"
    formatted = KdlDocument.parse(text)
    formatted.autoformat_config(FormatConfig.default)

    assert_equal "a 16 k=255\n", formatted.to_s
    config = FormatConfig.default
    config.entry_autoformate_keep = true
    kept = KdlDocument.parse(text)
    kept.autoformat_config(config)

    assert_equal "a 0x10 k=0xff\n", kept.to_s
    node = KdlNode.parse("a 0x10")
    node.autoformat_config(config)

    assert_equal "a 0x10\n", node.to_s
  end

  def test_an_empty_indent_indents_nothing
    document = KdlDocument.parse("a { b }\n")
    document.autoformat_config(FormatConfigBuilder.new.indent("").indent_level(5).build)

    assert_equal "a {\nb\n}\n", document.to_s
  end

  def test_a_config_is_not_used_up_or_changed_by_formatting
    config = FormatConfigBuilder.new.indent_level(1).build
    2.times { KdlDocument.parse("a").autoformat_config(config) }
    KdlNode.parse("a").autoformat_config(config)

    assert_equal 1, config.indent_level
  end

  def test_a_frozen_config_formats
    config = FormatConfig.default.freeze
    document = KdlDocument.parse("a { b }")
    document.autoformat_config(config)

    assert_equal "a {\n    b\n}\n", document.to_s
  end

  def test_autoformat_config_takes_a_config_and_nothing_else
    document = KdlDocument.parse("a   1")
    node = KdlNode.parse("a   1")
    [nil, 1, "x", :config, { indent: "  " }, FormatConfigBuilder.new, Object.new].each do |wrong|
      assert_raises(TypeError, wrong.inspect) { document.autoformat_config(wrong) }
      assert_raises(TypeError, wrong.inspect) { node.autoformat_config(wrong) }
    end
    assert_equal "a   1", document.to_s
    assert_equal "a   1", node.to_s
    assert_raises(ArgumentError) { document.autoformat_config }
    assert_raises(ArgumentError) { node.autoformat_config(FormatConfig.default, 1) }
  end

  def test_a_frozen_receiver_refuses_autoformat_config
    document = KdlDocument.parse("a   1").freeze
    node = KdlNode.parse("a   1").freeze

    assert_raises(FrozenError) { document.autoformat_config(FormatConfig.default) }
    assert_raises(FrozenError) { node.autoformat_config(FormatConfig.default) }
    assert_raises(FrozenError) { document.nodes.first.autoformat_config(FormatConfig.default) }
    assert_equal "a   1", document.to_s
  end

  def test_what_a_reader_answered_keeps_the_text_it_read
    document = KdlDocument.parse("a   1\n")
    read = document.nodes.first
    document.autoformat_config(FormatConfigBuilder.new.indent_level(1).build)

    assert_equal "a   1\n", read.to_s
    assert_equal "        a 1\n", document.to_s
  end

  def test_autoformat_config_reaches_what_a_block_lends_and_refuses_a_change_during_a_loan
    document = KdlDocument.parse("a   1\n")
    document.get_mut("a") { |node| node.autoformat_config(FormatConfig.default) }

    assert_equal "a 1\n", document.to_s
    assert_raises(RuntimeError) do
      document.get_mut("a") { document.autoformat_config(FormatConfig.default) }
    end
  end

  # The one input that makes kdl add past usize::MAX is refused first, with
  # the text kdl panics with where it checks overflow: the node's children
  # are formatted at indent_level + 1 (src/node.rs:319). Every node here has
  # no format, so kdl skips the loops that repeat the indent indent_level
  # times and would otherwise run first, which is how the boundary is
  # reachable without waiting 2**64 turns.
  def test_an_indent_level_kdl_cannot_add_one_to_is_refused_before_kdl_runs
    document = KdlDocument.parse("a { b { c } }")
    document.clear_format_recursive
    before = document.to_s
    config = FormatConfig.default
    config.indent_level = USIZE_MAX
    error = assert_raises(RangeError) { document.autoformat_config(config) }

    assert_equal ADD_OVERFLOW, error.message
    assert_equal before, document.to_s
    node = document.nodes.first.dup
    error = assert_raises(RangeError) { node.autoformat_config(config) }

    assert_equal ADD_OVERFLOW, error.message
    assert_equal before, document.to_s
    refute_predicate document, :frozen?
  end

  # A level is refused where some node with children is formatted at
  # usize::MAX: the level plus the most levels of nodes with children
  # that nest, passing usize::MAX. Below it kdl finishes, and here it does
  # at once, because no node has a format.
  def test_the_boundary_is_the_deepest_nest_of_nodes_with_children
    nest = KdlDocument.parse("a { b { c } }")
    nest.clear_format_recursive
    expected = nest.dup
    expected.autoformat_config(FormatConfig.default)
    config = FormatConfig.default
    # Two nodes with children nest (a, b), so a level of usize::MAX - 1 adds
    # one to usize::MAX - 1 and then to usize::MAX, and passes.
    config.indent_level = USIZE_MAX - 1
    error = assert_raises(RangeError) { nest.autoformat_config(config) }

    assert_equal ADD_OVERFLOW, error.message
    config.indent_level = USIZE_MAX - 2

    assert_nil nest.autoformat_config(config)
    assert_equal expected.to_s, nest.to_s

    flat = KdlDocument.parse("a b c")
    flat.clear_format_recursive
    flat_expected = flat.dup
    flat_expected.autoformat_config(FormatConfig.default)
    config.indent_level = USIZE_MAX

    assert_nil flat.autoformat_config(config)
    assert_equal flat_expected.to_s, flat.to_s
  end

  def test_a_node_without_children_is_formatted_at_the_largest_level
    node = KdlNode.parse("a 1")
    node.clear_format
    config = FormatConfig.default
    config.indent_level = USIZE_MAX

    assert_nil node.autoformat_config(config)
    assert_equal "a 1\n", node.to_s
  end

  def test_a_parsed_tree_is_refused_at_the_largest_level_instead_of_repeating_the_indent_forever
    config = FormatConfig.default
    config.indent_level = USIZE_MAX
    document = KdlDocument.parse("a { b }")

    assert_raises(RangeError) { document.autoformat_config(config) }
    assert_equal "a { b }", document.to_s
  end

  def test_a_deep_document_formats_on_another_thread
    answer = in_child(<<~RUBY)
      Thread.new do
        depth = 12_000
        document = Ferro::Kdl::KdlDocument.parse(("a {" * depth) + ("}" * depth))
        config = Ferro::Kdl::FormatConfigBuilder.new.indent("").build
        document.autoformat_config(config)
        refused = begin
          config.indent_level = 2**64 - 1
          document.autoformat_config(config)
        rescue RangeError => error
          error.message
        end
        [document.to_s.lines.size, refused]
      end.value
    RUBY

    assert_equal [(12_000 * 2) + 1, ADD_OVERFLOW], answer
  end

  def test_another_ractor_is_refused_an_unfrozen_config_or_builder
    [["Ferro::Kdl::FormatConfig.default", "FormatConfig"], ["Ferro::Kdl::FormatConfigBuilder.new", "FormatConfigBuilder"]].each do |make, name|
      result = run_script(<<~RUBY)
        -> do
          value = #{make}
          Ractor.new(value) { |copy| copy.class.name }.value
        rescue TypeError, Ractor::Error => e
          [e.class.name, e.message]
        end.call
      RUBY

      assert_kind_of Array, result, "a #{name} crossed to another Ractor"
      if RUBY_VERSION >= "4.1"
        assert_equal "Ractor::Error", result.first
        assert_match(/\Acan not copy (a )?Ferro::Kdl::/, result.last)
      else
        assert_equal "TypeError", result.first
        assert_equal "can't copy Ferro::Kdl::#{name}: kdl's #{name} is not Clone", result.last
      end
    end
  end

  def test_a_frozen_config_or_builder_is_shared_with_another_ractor
    result = run_script(<<~RUBY)
      config = Ferro::Kdl::FormatConfigBuilder.new.indent_level(1).indent("  ").build.freeze
      builder = Ferro::Kdl::FormatConfigBuilder.new.indent_level(3).freeze
      shared = Ractor.new(config, builder) do |sent, sent_builder|
        [sent.object_id, sent_builder.object_id, sent.indent, sent_builder.build.indent_level]
      end.value
      [Ractor.shareable?(config), Ractor.shareable?(builder), shared[0] == config.object_id,
        shared[1] == builder.object_id, shared[2], shared[3]]
    RUBY

    assert_equal [true, true, true, true, "  ", 3], result
  end

  def test_made_shareable_a_config_is_shared_and_still_frozen
    result = run_script(<<~RUBY)
      config = Ractor.make_shareable(Ferro::Kdl::FormatConfig.default)
      [config.frozen?, Ractor.new(config) { |sent| sent.indent }.value]
    RUBY

    assert_equal [true, "    "], result
  end

  private def run_script(script)
    return in_child(script) if Gem.win_platform?

    experimental = Warning[:experimental]
    Warning[:experimental] = false
    JSON.parse(JSON.generate(eval(script, Object.new.instance_eval { binding })))
  ensure
    Warning[:experimental] = experimental unless Gem.win_platform?
  end
end
