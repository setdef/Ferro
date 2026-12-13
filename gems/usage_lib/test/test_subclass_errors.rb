# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require_relative "test_helper"

# An exception class's +new+ on a subclass answers the subclass with the
# fields it was given, as Ruby's Exception.new does
# (docs/contributors/design/translation.md, the rows for a class method on a
# subclass).
class TestSubclassErrors < Minitest::Test
  include UsageSuite

  E = U::Error

  # What each parameter of a variant's constructor is given.
  GIVEN = {
    text: "t",
    text2: "t2",
    token: "s",
    reason: "r",
    input: "i",
    group: "g",
    members: "m",
    clause: "c",
    arg: "a",
    name: "n",
    value: "v",
    prefix: "p",
    path: "p",
    min: 1,
    max: 2,
    got: 3,
    instance: 1,
    bytes: "\xFF".b,
    names: ["N"],
    span: U::Miette::SourceSpan.default,
    source: U::Miette::NamedSource.new("n", "src"),
    io_error: IOError.new("io"),
    error: nil,
  }.freeze

  # The variants that hold a value of a crate Ruby cannot make, so Ruby cannot
  # build them: a kdl or tera error, which only usage-lib raises.
  UNBUILDABLE = [E::UsageErr::KdlError, *(E::UsageErr::TeraError if E::UsageErr.const_defined?(:TeraError, false))].freeze

  VARIANTS = ([E::EnumParseError, U::Miette::MietteError, *E::UsageErr.constants.map { |name| E::UsageErr.const_get(name) }]
    .select { |klass| klass.is_a?(Class) && klass < StandardError } - UNBUILDABLE).freeze

  # Arguments for the constructor of +klass+.
  def given(klass)
    positional = []
    keywords = {}
    klass.instance_method(:initialize).parameters.each do |kind, name|
      value = (name == :error) ? error_for(klass) : GIVEN.fetch(name)
      (kind == :keyreq) ? keywords[name] = value : positional << value
    end
    [positional, keywords]
  end

  def error_for(klass)
    case klass.name.split("::").last
    when "Miette" then U::Miette::MietteError.new("m")
    when "Strum" then E::EnumParseError.new("x")
    end
  end

  VARIANTS.each do |klass|
    label = klass.name.delete_prefix("Ferro::UsageLib::").gsub("::", "_").downcase

    define_method(:"test_#{label}_new_on_a_subclass_answers_the_subclass_with_its_fields") do
      positional, keywords = given(klass)
      parent = klass.new(*positional, **keywords)
      subclasses_of(klass).each do |sub|
        made = sub.new(*positional, **keywords)
        assert_instance_of sub, made
        assert_kind_of klass, made
        assert_equal parent.message, made.message
        assert_equal parent.debug, made.debug if parent.respond_to?(:debug)
        assert_equal parent.deconstruct, made.deconstruct if parent.respond_to?(:deconstruct)
        assert_equal parent.deconstruct_keys(nil), made.deconstruct_keys(nil) if parent.respond_to?(:deconstruct_keys)
      end
    end
  end

  def test_a_kdl_or_tera_error_cannot_be_built_from_ruby
    UNBUILDABLE.each do |klass|
      positional, keywords = given(klass)

      assert_raises(TypeError, klass.name) { klass.new(*positional, **keywords) }
    end
  end

  def test_a_subclass_of_a_variant_is_raised_and_rescued_as_the_subclass
    sub, = subclasses_of(E::UsageErr::InvalidSpec)
    error = assert_raises(sub) { raise sub.new("t") }
    assert_equal "Invalid usage spec: t", error.message
    assert_equal ["t"], error.deconstruct
  end

  def test_exception_on_a_subclass_answers_the_subclass
    sub, = subclasses_of(E::UsageErr::InvalidSpec)
    assert_instance_of sub, sub.exception("t")
  end

  def test_a_subclass_carries_a_subclass_of_miette_error_into_a_native_value
    sub, = subclasses_of(U::Miette::MietteError)
    wrapped = E::UsageErr::Miette.new(sub.new("m"))
    assert_equal "Invalid usage config: m", wrapped.message
  end
end
