# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT
#++

require_relative "test_helper"

# An instance of a subclass, named or anonymous, answers each public instance
# method as an instance of its parent does, and goes wherever the parent's
# instance goes as an argument (docs/contributors/design/translation.md, the
# rows for a class method on a subclass).
class TestSubclassInstances < Minitest::Test
  include UsageSuite

  Base = U::Spec::ConfigType::Base
  Type = U::Spec::ConfigType::SpecConfigType
  Value = U::Spec::Config::SpecConfigValue

  # Each class with a constructor, and what it is given.
  INSTANCES = [
    [Value::Bool, [true]],
    [Value::Int, [1]],
    [Value::Float, [1.5]],
    [Value::String, ["a"]],
    [Base::Custom, ["c"]],
    [Type::Base, [Base::Bool]],
    [Type::List, [Type::Base.new(Base::Bool)]],
    [Type::Set, [Type::Base.new(Base::Bool)]],
    [Type::Map, [Base::String, Type::Base.new(Base::Int)]],
    [Type::Option, [Type::Base.new(Base::Bool)]],
    [Type::Union, [[Type::Base.new(Base::Bool)]]],
    [U::Parse::ParseValue::Bool, [true]],
    [U::Parse::ParseValue::String, ["x"]],
    [U::Parse::ValueOrigin::Env, ["A"]],
  ].freeze

  METHODS = %i[debug to_s simplified is_optional].freeze

  # Data's own to_s shows the class's name, which a subclass's differs in.
  def gem_method?(klass, name)
    klass.method_defined?(name) && klass.instance_method(name).owner.name.to_s.start_with?("Ferro::")
  end

  INSTANCES.each do |klass, given|
    label = klass.name.delete_prefix("Ferro::UsageLib::").gsub("::", "_").downcase

    define_method(:"test_#{label}_instance_of_a_subclass_answers_the_parents_methods") do
      parent = klass.new(*given)
      subclasses_of(klass).each do |sub|
        made = sub.new(*given)
        METHODS.select { |name| gem_method?(klass, name) }.each do |name|
          assert_equal parent.public_send(name), made.public_send(name), "#{sub}##{name}"
        end
      end
    end
  end

  def test_a_subclass_instance_of_a_config_value_is_a_default_value
    subclasses_of(Value::Int).each do |sub|
      prop = U::Spec::Config::SpecConfigProp.new
      prop.default = sub.new(7)
      assert_equal Value::Int.new(7).debug, prop.default.debug
    end
  end

  def test_a_subclass_instance_of_a_config_type_is_a_value_type
    subclasses_of(Type::Base).each do |sub|
      prop = U::Spec::Config::SpecConfigProp.new
      prop.value_type = sub.new(Base::Bool)
      assert_equal Type::Base.new(Base::Bool).debug, prop.value_type.debug
    end
  end
end
