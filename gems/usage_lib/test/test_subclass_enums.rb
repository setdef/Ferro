# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require_relative "test_helper"

# A class method that looks up a closed enum's predefined value answers that
# value whatever its receiver, as Rust's enum has no other values
# (docs/contributors/design/translation.md, the rows for a class method on a
# subclass).
class TestSubclassEnums < Minitest::Test
  include UsageSuite

  # Each enum with the classes' own word for its first variant, which
  # +from_str+ reads.
  # A build without the markdown feature has no MarkdownTheme
  # (gems/usage_lib/docs/contributors/design.md, "Cargo features").
  MARKDOWN = U.const_defined?(:Docs, false) && U::Docs.const_defined?(:Markdown, false)

  ENUMS = [
    (U::Docs::Markdown::MarkdownTheme if MARKDOWN),
    U::Framing,
    U::Go::ValueType,
    U::Spec::Arg::SpecDoubleDashChoices,
    U::Spec::Config::SpecConfigFileScope,
    U::Spec::Config::SpecConfigMerge,
    U::Spec::Config::SpecConfigScope,
    U::Spec::DataTypes::SpecDataTypes,
    U::Spec::Effect::SpecCommandEffect,
    U::Spec::Flag::SpecFlagAction,
    U::Spec::UnknownFlags::UnknownFlags,
    U::Warn::WarningKind,
  ].compact.freeze

  ENUMS.each do |klass|
    label = klass.name.delete_prefix("Ferro::UsageLib::").gsub("::", "_").downcase

    if klass.respond_to?(:default)
      define_method(:"test_#{label}_default_answers_the_variant_whatever_the_receiver") do
        subclasses_of(klass).each { |sub| assert_same klass.default, sub.default, sub.inspect }
      end
    end

    next unless klass.respond_to?(:from_str)

    word = (klass == U::Go::ValueType) ? "int" : klass.__send__(:variants_in_order).first.to_s

    define_method(:"test_#{label}_from_str_answers_the_variant_whatever_the_receiver") do
      subclasses_of(klass).each { |sub| assert_same klass.from_str(word), sub.from_str(word), sub.inspect }
    end

    define_method(:"test_#{label}_from_str_raises_the_crates_error_on_a_subclass") do
      expected = assert_raises(StandardError) { klass.from_str("typo") }
      subclasses_of(klass).each do |sub|
        error = assert_raises(expected.class, sub.inspect) { sub.from_str("typo") }
        assert_equal expected.message, error.message
      end
    end
  end
end
