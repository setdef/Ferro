# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require_relative "test_helper"

# The gem adds nothing usage-lib lacks, so a public class answers no class
# method that the gem's own private modules define for its machinery
# (docs/contributors/adr/006.md). A caller who came to rely on one would
# hold the gem to it.
class TestMachinery < Minitest::Test
  include UsageSuite

  def test_no_public_class_answers_a_class_method_a_private_module_defines
    offenders = public_modules.flat_map do |mod|
      mod.singleton_class.public_instance_methods.filter_map do |name|
        owner = mod.method(name).owner
        "#{mod}.#{name} (from #{owner})" if gem_machinery?(owner)
      end
    end

    assert_empty offenders
  end

  def test_each_machinery_method_is_private_on_a_class_that_uses_it
    {
      field_kinds: U::Error::UsageErr::MissingArg,
      named_fields?: U::Error::UsageErr::MissingArg,
      variant_class: U::Miette::MietteError,
      variants_in_order: U::SpecFlagAction,
    }.each do |name, klass|
      refute_respond_to klass, name
      assert_includes klass.private_methods, name
    end
  end

  # Each public class and module of the gem: the gem's module, and each
  # class or module that a public constant of it, or of one of them, names
  # under its own name.
  private def public_modules
    found = [U]
    found.each do |owner|
      owner.constants(false).each do |constant|
        value = owner.const_get(constant, false)
        found << value if value.is_a?(Module) && value.name == "#{owner.name}::#{constant}"
      end
    end
    found
  end

  # Whether +owner+ is a module of the gem that no public constant names.
  private def gem_machinery?(owner)
    owner.name&.start_with?("Ferro::UsageLib::") && !public_modules.include?(owner)
  end
end
