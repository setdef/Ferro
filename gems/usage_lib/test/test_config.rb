# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"

# The config model (gems/usage_lib/docs/contributors/design.md, "The config
# tree"), with the tests of usage-lib 7.5.0's src/spec/config_type.rs and specs
# that declare a config block.
class TestConfig < Minitest::Test
  include UsageSuite

  C = U::Spec::Config
  T = U::Spec::ConfigType::SpecConfigType
  B = U::Spec::ConfigType::Base
  V = C::SpecConfigValue

  SPEC = <<~KDL
    bin "tool"
    config {
      prop "color" default=#true env="TOOL_COLOR" help="Whether to color output"
      prop "jobs" type="uint" default=4
      prop "log.level" type="string" {
        choices {
          choice "info"
          choice "debug" help="Everything"
        }
      }
    }
  KDL

  def config
    spec(SPEC).config
  end

  def test_a_spec_reads_its_config_properties
    props = config.props

    assert_equal ["color", "jobs", "log.level"], props.keys
    assert_equal V::Bool.new(true), props.fetch("color").default
    assert_equal "TOOL_COLOR", props.fetch("color").env
    assert_equal "Whether to color output", props.fetch("color").help
    assert_equal V::Int.new(4), props.fetch("jobs").default
    assert_equal T::Base.new(B::Uint), props.fetch("jobs").value_type
    assert_equal %w[info debug], props.fetch("log.level").choices.map { |choice| choice.value.display }
    assert_equal "Everything", props.fetch("log.level").choices.last.help
    refute config.is_empty
    assert U::Spec.default.config.is_empty
  end

  def test_a_config_changes_and_writes_back_as_kdl
    spec = spec(SPEC)
    config = spec.config.dup
    prop = C::SpecConfigProp.new.default_value(1.5).help("Ratio")
    config.props = config.props.merge("ratio" => prop)
    spec.config = config

    assert_equal V::Float.new(1.5), spec.config.props.fetch("ratio").default
    assert_equal ["Ratio"], [spec(spec.to_s).config.props.fetch("ratio").help]
  end

  def test_the_enums_read_and_write_their_words
    assert_same C::SpecConfigFileScope::Project, C::SpecConfigFileScope.default
    assert_same C::SpecConfigMerge::Deep, C::SpecConfigMerge.from_str("deep")
    assert_equal "env", C::SpecConfigScope::Env.to_s
    assert_raises(U::Error::EnumParseError) { C::SpecConfigScope.from_str("nowhere") }
  end

  def test_a_config_value_comes_from_ruby_values
    assert_equal V::Bool.new(false), V.from(false)
    assert_equal V::Int.new(3), V.from(3)
    assert_equal "1.0", V.from(1.0).display
    assert_equal "x", V.from("x").display
    assert_equal "Int(3)", V.from(3).debug
    assert_raises(TypeError) { V.from(:x) }
    assert_raises(RangeError) { V::Int.new(2 ** 63) }
    assert_pattern { V.from(3) => V::Int[3] }
  end

  def test_the_structs_compare_and_default_as_usage_derives
    assert_equal C::SpecConfigProp.new, C::SpecConfigProp.default
    refute_equal C::SpecConfigProp.new.help("a"), C::SpecConfigProp.new
    assert_equal C::SpecConfig.default, C::SpecConfig.new({})
    file = C::SpecConfigFile.default
    file.path = "tool.toml"

    assert_same C::SpecConfigFileScope::Project, file.scope
    assert_raises(NoMethodError) { C::SpecConfigChoice.new }
  end

  # SPDX-SnippetBegin
  # SPDX-SnippetCopyrightText: 2025 Jeff Dickey
  # SPDX-License-Identifier: MIT
  # SPDX-SnippetComment: the tests of usage-lib 7.5.0 src/spec/config_type.rs:254-361

  def test_every_shape_round_trips_through_its_own_spelling
    [
      "bool",
      "string",
      "uint",
      "path",
      "duration",
      "object",
      "list<string>",
      "set<path>",
      "map<string, string>",
      "option<int>",
      "list<map<string, list<string>>>",
      "bool|string",
      "option<list<string>>",
].each do |text|
      assert_equal text, T.from_str(text).to_s
    end
  end

  def test_familiar_spellings_are_accepted
    assert_equal T::Base.new(B::Bool), T.from_str("boolean")
    assert_equal T::Base.new(B::Uint), T.from_str("usize")
    assert_equal T::Base.new(B::Float), T.from_str("number")
    assert_equal T::List.new(T::Base.new(B::String)), T.from_str("array<string>")
    assert_equal T::Option.new(T::Base.new(B::Path)), T.from_str("optional<path>")
    assert_equal T::Map.new(B::String, T::Base.new(B::String)), T.from_str("map<string>")
  end

  def test_an_unknown_name_is_kept_rather_than_refused
    type = T.from_str("crate::PythonUvVenvAuto")

    assert_equal T::Base.new(B::Custom.new("crate::PythonUvVenvAuto")), type
    assert_equal "crate::PythonUvVenvAuto", type.to_s
    assert_equal "list<Weird>", T.from_str("list<Weird>").to_s
  end

  def test_a_malformed_type_is_an_error
    [
      "list<string",
      "list<>",
      "map<string, int, extra>",
      "int<x>",
      "bool|",
      "|bool",
      "bool||string",
      "map<string,>",
      "map<,string>",
].each do |text|
      assert_raises(U::Error::UsageErr::InvalidInput, text) { T.from_str(text) }
    end
  end

  # SPDX-SnippetEnd

  def test_a_type_simplifies_and_says_whether_it_is_optional
    assert_equal T::List.new(T::Base.new(B::Int)), T.from_str("option<list<int>>").simplified
    assert_equal T::Base.new(B::Bool), T.from_str("bool|string").simplified
    assert T.from_str("option<int>").is_optional
    refute T.from_str("int").is_optional
    assert_equal T::Base.new(B::String), T.default
    assert_equal B::Bool, B.from("boolean")
    assert_equal B::Custom.new("x"), B.from("x")
    assert_equal "Base(Bool)", T.from_str("bool").debug
    assert_raises(TypeError) { T::List.new("bool") }
    assert_raises(TypeError) { T::Map.new(T.default, T.default) }
  end
end
