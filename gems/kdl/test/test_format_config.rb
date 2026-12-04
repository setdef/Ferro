# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: Apache-2.0
#++

require "test_helper"

# FormatConfig and FormatConfigBuilder (kdl 6.7.1 src/fmt.rs:3-112;
# doc/contributors/design/gems/kdl.md, "Formatting configuration").
class TestFormatConfig < Minitest::Test
  include KdlSuite

  FormatConfig = Ferro::Kdl::FormatConfig
  FormatConfigBuilder = Ferro::Kdl::FormatConfigBuilder

  USIZE_MAX = (2 ** 64) - 1

  class NamedConfig < FormatConfig; end
  class NamedBuilder < FormatConfigBuilder; end

  #--
  # SPDX-SnippetBegin
  # SPDX-License-Identifier: Apache-2.0
  # SPDX-SnippetCopyrightText: 2020 Kat Marchán
  # SPDX-SnippetComment: the builder test of kdl 6.7.1 src/fmt.rs:157-174,
  #   ported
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
