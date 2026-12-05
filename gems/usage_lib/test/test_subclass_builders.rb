# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT
#++

require_relative "test_helper"

# A builder a subclass asks for builds the subclass's value, and a subclass of
# a builder is a builder of its own class
# (docs/contributors/design/translation.md, the rows for a class method on a
# subclass).
class TestSubclassBuilders < Minitest::Test
  include UsageSuite

  # Each value class with its builder, and what the builder is given to build.
  BUILDERS = {
    U::SpecFlag => [U::SpecFlagBuilder, -> (builder) { builder.long("force") }],
    U::SpecArg => [U::SpecArgBuilder, -> (builder) { builder.name("file") }],
    U::SpecCommand => [U::SpecCommandBuilder, -> (builder) { builder.name("run") }],
  }.freeze

  BUILDERS.each do |klass, (builder_class, configure)|
    label = klass.name.split("::").last.downcase

    define_method(:"test_#{label}_builder_on_a_subclass_builds_the_subclass") do
      subclasses_of(klass).each do |sub|
        built = configure.call(sub.builder).build
        assert_instance_of sub, built
        assert_equal configure.call(klass.builder).build.debug, built.debug
      end
    end

    define_method(:"test_#{label}_builder_on_the_class_itself_still_builds_the_class") do
      assert_instance_of klass, configure.call(klass.builder).build
    end

    define_method(:"test_#{label}_builder_on_a_subclass_keeps_its_class_through_dup_and_a_frozen_build") do
      sub, = subclasses_of(klass)
      builder = configure.call(sub.builder)
      assert_instance_of sub, builder.dup.build
      assert_instance_of sub, builder.freeze.build
      assert_instance_of sub, builder.build
    end

    define_method(:"test_#{label}_builder_on_a_subclass_keeps_its_class_out_of_a_callers_instance_variables") do
      sub, = subclasses_of(klass)
      builder = configure.call(sub.builder)
      assert_empty builder.instance_variables
      refute_includes builder.inspect, sub.inspect
      assert_instance_of sub, builder.dup.build
    end

    define_method(:"test_#{label}_builder_subclass_may_use_an_instance_variable_named_built") do
      builder = Class.new(builder_class).new
      builder.instance_variable_set(:@built, 5)
      assert_instance_of klass, configure.call(builder).build
      assert_equal 5, builder.instance_variable_get(:@built)

      sub, = subclasses_of(klass)
      kept = configure.call(sub.builder)
      kept.instance_variable_set(:@built, 5)
      assert_instance_of sub, kept.dup.build
      assert_instance_of sub, kept.build
    end

    define_method(:"test_#{label}_builder_class_new_and_default_answer_the_receiver") do
      subclasses_of(builder_class).each do |sub|
        assert_instance_of sub, sub.new
        assert_instance_of sub, sub.default
        assert_instance_of klass, configure.call(sub.new).build
      end
    end
  end
end
