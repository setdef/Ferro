# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"
require "rbs"
require "rbs/test"

# The gem's RBS signatures against values. Steep checks the gem's lib, not
# its tests, so this is what fails when a signature turns away an argument
# the gem takes at run time.
class TestSignatures < Minitest::Test
  include IdnaSuite

  # An object that answers +call+, though it is no Proc.
  class Decider
    def call(_label, _tld, _is_bidi)
      true
    end

    def decide(_label, _tld, _is_bidi)
      true
    end
  end

  def test_output_as_unicode_is_signed_as_any_object_that_answers_call
    type = RBS::Parser.parse_type("::Ferro::Idna::Uts46::Uts46::callable")
    decider = Decider.new

    assert signed?(type, -> (_label, _tld, _is_bidi) { true })
    assert signed?(type, proc { true })
    assert signed?(type, decider)
    assert signed?(type, decider.method(:decide))
    assert signed?(type, decider.method(:call))
    refute signed?(type, 42)
    refute signed?(type, "call")
  end

  def test_the_gem_takes_what_the_signature_does
    decider = Decider.new
    uts46 = Uts46::Uts46.new
    allow = Uts46::Hyphens::Allow

    [decider, decider.method(:decide), -> (*) { true }].each do |callable|
      assert_equal ["☕.example", nil],
        uts46.to_user_interface("xn--53h.example", Uts46::AsciiDenyList::URL, allow, callable)
    end
  end

  private def signed?(type, value)
    @checker ||= begin
      loader = RBS::EnvironmentLoader.new
      loader.add(path: Pathname(File.join(ROOT, "sig")))
      builder = RBS::DefinitionBuilder.new(env: RBS::Environment.from_loader(loader).resolve_type_names)
      RBS::Test::TypeCheck.new(self_class: Object, instance_class: Object, class_class: Class,
        builder:, sample_size: 100, unchecked_classes: [])
    end
    @checker.value(value, type)
  end
end
