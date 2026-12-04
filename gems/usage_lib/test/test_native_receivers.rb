# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT
#++

require_relative "test_helper"

# The native helpers that wrap a value in a class the caller gives are
# reachable from Ruby through const_get, so each refuses a class that is
# not the wrapped type's class or a subclass of it: a native object of
# Integer or String would crash the VM when Ruby called a method on it.
class TestNativeReceivers < Minitest::Test
  include UsageSuite

  def test_a_helper_refuses_a_class_that_is_not_the_wrapped_types_or_a_subclass
    native = U.const_get(:Native)
    helpers = {
      spec_from_str: [U::Spec, %(name "x"\nbin "x"\n)],
      flag_from_str: [U::SpecFlag, "--force"],
      arg_from_str: [U::SpecArg, "<name>"],
      arg_from: [U::SpecArg, "<name>"],
    }
    helpers.each do |name, (own, argument)|
      unrelated = helpers.values.map(&:first).find { |klass| klass != own }
      [Integer, String, Object, unrelated].each do |klass|
        assert_raises(TypeError, "#{name} as #{klass}") { native.public_send(name, klass, argument) }
      end
      refute_nil native.public_send(name, Class.new(own), argument), "#{name} as a subclass"
    end
  end

  def test_a_renderer_helper_refuses_a_class_that_is_not_its_own_or_a_subclass
    native = U.const_get(:Native)
    spec = spec(%(name "x"\nbin "x"\n))
    { markdown_new: "Markdown", manpage_new: "Manpage" }.each do |name, feature|
      next unless U.const_defined?(:Docs, false) && U::Docs.const_defined?(feature, false)

      [Integer, String, Object, U::Spec].each do |klass|
        assert_raises(TypeError, "#{name} as #{klass}") { native.public_send(name, klass, spec) }
      end
    end
  end
end
