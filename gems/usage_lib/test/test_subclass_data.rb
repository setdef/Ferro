# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT
#++

require_relative "test_helper"

# The class methods of the gem's Ruby-defined value classes answer an
# instance of their receiver, as the native ones do
# (docs/contributors/design/translation.md, the rows for a class method on a
# subclass).
class TestSubclassData < Minitest::Test
  include UsageSuite

  SPAN = U::Miette::SourceSpan.default
  PRESENT = U::Selector::Present.new(flag: "f")

  # Each class with a class method that makes a value, and what it is given:
  # positional arguments, or a Hash of keywords.
  CALLS = [
    [U::Warning, :flag, ["f", "m", "1.0", "2.0"]],
    [U::Warning, :command, ["c", "m", "1.0", "2.0"]],
    [U::Warning, :env, %w[E R]],
    [U::Warning, :new, { kind: U::WarningKind::Other, name: "n", message: nil, warn_at: nil, remove_at: nil, replacement: nil }],
    [U::SpecAdmonition, :note, ["t"]],
    [U::SpecAdmonition, :warning, ["t"]],
    [U::SpecAdmonition, :new, [U::SpecAdmonitionKind::Note, "t"]],
    [U::Go::GoOptions, :default, []],
    [U::Go::GoOptions, :new, { package: "p" }],
    [U::SpecChoice, :default, []],
    [U::SpecChoiceAlias, :default, []],
    [U::SpecChoice, :new, { value: "v", help: nil, hide: false, aliases: [] }],
    [
      U::Complete::CompleteOptions,
      :new,
      {
            usage_bin: "u", shell: "bash", bin: "b", cache_key: nil, spec: nil, usage_cmd: nil, source_file: nil
          },
],
    [U::Miette::SourceSpan, :default, []],
    [U::Miette::SourceSpan, :from, [[0, 1]]],
    [U::Miette::SourceOffset, :default, []],
    [U::Miette::SourceOffset, :from, [3]],
    [U::Miette::NamedSource, :new, %w[n s]],
    [U::Miette::Error, :new, [U::Miette::MietteError.new("m")]],
    [U::Miette::Error, :msg, ["m"]],
    [U::Miette::Error, :from, [U::Error::UsageErr::MissingFlag.new("t")]],
    [U::Parse::ParseValue::Bool, :new, [true]],
    [U::Parse::ParseValue::String, :new, ["x"]],
    [U::Parse::ValueOrigin::Env, :new, ["A"]],
    [U::Spec::Config::SpecConfigValue::Int, :new, [1]],
    [U::Spec::ConfigType::Base::Custom, :new, ["c"]],
    [U::Selector::Present, :new, { flag: "f" }],
    [U::Selector::Value, :new, { flag: "f", value: "v" }],
    [U::Sdk::SdkOutput, :new, { files: [] }],
  ].freeze

  # What a value shows of itself, which a subclass's value shares with the parent's.
  def shown(value)
    return value.deconstruct if value.respond_to?(:deconstruct)

    value.respond_to?(:debug) ? value.debug : value.to_s
  end

  CALLS.each do |klass, meth, given|
    label = "#{klass.name.delete_prefix('Ferro::UsageLib::').gsub('::', '_').downcase}_#{meth}"
    positional, keywords = given.is_a?(Hash) ? [[], given] : [given, {}]

    define_method(:"test_#{label}_answers_an_instance_of_its_receiver") do
      parent = klass.public_send(meth, *positional, **keywords)
      subclasses_of(klass).each do |sub|
        made = sub.public_send(meth, *positional, **keywords)
        assert_instance_of sub, made
        assert_equal shown(parent), shown(made)
      end
    end
  end

  def test_parser_new_answers_an_instance_of_its_receiver
    subclasses_of(U::Parse::Parser).each { |sub| assert_instance_of sub, sub.new(U::Spec.default) }
  end
end
