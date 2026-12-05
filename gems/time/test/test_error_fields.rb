# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# The fields of an error class stand for Rust field types: a name for a
# `&'static str`, a flag for a `bool`, an index for a `usize`
# (time 0.3.55, src/error/component_range.rs and
# src/error/invalid_format_description.rs). A value of another class has no
# crate value behind it, so `new` raises TypeError, as Rust's type checker
# would refuse it; an Integer a `usize` cannot hold raises RangeError
# (docs/contributors/design/translation.md, "The error rule").
class TestErrorFields < Minitest::Test
  include TimeSuite

  E = Ferro::Time::Error
  IFD = E::InvalidFormatDescription

  # Each class with its fields' kinds in order: :name, :flag, or :index.
  CLASSES = {
    E::ComponentRange => %i[name flag],
    E::Format::InvalidComponent => %i[name],
    E::Format::ComponentRange => %i[name flag],
    E::ParseFromDescription::InvalidComponent => %i[name],
    E::TryFromParsed::ComponentRange => %i[name flag],
    E::Parse::TryFromParsed::ComponentRange => %i[name flag],
    E::Parse::ParseFromDescription::InvalidComponent => %i[name],
    IFD::UnclosedOpeningBracket => %i[index],
    IFD::InvalidComponentName => %i[name index],
    IFD::InvalidModifier => %i[name index],
    IFD::MissingComponentName => %i[index],
    IFD::MissingRequiredModifier => %i[name index],
    IFD::Expected => %i[name index],
    IFD::NotSupported => %i[name name index],
    IFD::DuplicateModifier => %i[name index],
    IFD::InvalidModifierCombination => %i[name name index],
  }.freeze

  VALID = { name: "day", flag: true, index: 3 }.freeze
  # A value of each kind's wrong classes: a Symbol for a name, nil and 0 for
  # a flag (Ruby's truthiness is no bool), a Float and a String for an index.
  WRONG = {
    name: [:day, nil, 1],
    flag: [nil, 0, "true"],
    index: [1.5, "1", nil],
  }.freeze

  def test_every_error_class_with_fields_is_listed
    found = []
    deprecated = Warning[:deprecated]
    Warning[:deprecated] = false
    walk = -> (mod) do
      mod.constants(false).each do |name|
        constant = mod.const_get(name, false)
        next unless constant.is_a?(Class) && constant <= E && constant.name.to_s.start_with?(mod.name.to_s)

        found << constant if constant.instance_method(:initialize).arity.positive?
        walk.call(constant)
      end
    end
    walk.call(E)
    assert_equal found.sort_by(&:name), CLASSES.keys.sort_by(&:name)
  ensure
    Warning[:deprecated] = deprecated
  end

  def test_the_valid_fields_make_an_error
    CLASSES.each do |klass, kinds|
      error = klass.new(*kinds.map { |kind| VALID.fetch(kind) })
      assert_instance_of klass, error
    end
  end

  def test_a_field_of_the_wrong_class_raises_type_error
    CLASSES.each do |klass, kinds|
      kinds.each_with_index do |kind, position|
        WRONG.fetch(kind).each do |wrong|
          arguments = kinds.map { |other| VALID.fetch(other) }
          arguments[position] = wrong
          error = assert_raises(TypeError, "#{klass}.new(#{arguments.inspect[1..-2]})") { klass.new(*arguments) }
          assert_match(/\Ano implicit conversion of #{wrong.class} into /, error.message)
        end
      end
    end
  end

  def test_an_index_outside_a_usize_raises_range_error
    CLASSES.each do |klass, kinds|
      position = kinds.index(:index) or next
      [-1, 2 ** 64].each do |wrong|
        arguments = kinds.map { |other| VALID.fetch(other) }
        arguments[position] = wrong
        assert_raises(RangeError, "#{klass}.new(#{arguments.inspect[1..-2]})") { klass.new(*arguments) }
      end
      [0, (2 ** 64) - 1].each do |edge|
        arguments = kinds.map { |other| VALID.fetch(other) }
        arguments[position] = edge
        assert_equal edge, klass.new(*arguments).debug.scan(/\d+/).last.to_i
      end
    end
  end

  def test_a_refused_field_leaves_no_error
    assert_raises(TypeError) { E::ComponentRange.new(:day, true) }
    assert_raises(TypeError) { E::ComponentRange.new("day", nil) }
    assert_raises(TypeError) { E::Format::InvalidComponent.new(1) }
    assert_raises(TypeError) { IFD::UnclosedOpeningBracket.new(1.5) }
    assert_raises(RangeError) { IFD::UnclosedOpeningBracket.new(-1) }
  end
end
