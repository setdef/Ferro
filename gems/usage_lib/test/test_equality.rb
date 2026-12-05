# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"

# `==`, `eql?`, and `hash` follow the derives of usage-lib 7.5.0's types
# (docs/contributors/design/translation.md, the equality rows;
# docs/contributors/design/gems/usage_lib.md, "Equality"): `==` follows
# `PartialEq` and is Ruby's identity where the crate derives none, and
# `eql?` and `hash` follow the crate only where it derives `Hash` as well as
# `Eq`.
class TestEquality < Minitest::Test
  include UsageSuite

  P = Ferro::UsageLib::Parse
  Cfg = U::Spec::Config
  CfgType = U::Spec::ConfigType

  # Each pair is two values built alike, whose type derives `PartialEq` and
  # no `Hash` (the paths are in the test names below).
  private def derives_partial_eq_without_hash
    {
      "ValueOrigin::Env (src/parse.rs:282)" => [P::ValueOrigin::Env.new("A"), P::ValueOrigin::Env.new("A")],
      "ValueOrigin::DefaultIf (src/parse.rs:282)" =>
        [P::ValueOrigin::DefaultIf.new("s", nil), P::ValueOrigin::DefaultIf.new("s", nil)],
      "SpecChoice (src/spec/choices.rs:57)" => [U::SpecChoice.new("a", nil, false, []), U::SpecChoice.new("a", nil, false, [])],
      "SpecChoiceAlias (src/spec/choices.rs:68)" => [U::SpecChoiceAlias.new("x", true), U::SpecChoiceAlias.new("x", true)],
      "SpecRequiresIf (src/spec/flag.rs:65)" => [U::SpecRequiresIf.new("a", "b"), U::SpecRequiresIf.new("a", "b")],
      "SpecDefaultIf (src/spec/flag.rs:86)" =>
        [U::SpecDefaultIf.new("--a", "x", "v"), U::SpecDefaultIf.new("--a", "x", "v")],
      "SpecRequiredIfEq (src/spec/arg.rs:19)" => [U::SpecRequiredIfEq.new("a", "b"), U::SpecRequiredIfEq.new("a", "b")],
      "Selector::Value (src/spec/output.rs:118)" =>
        [U::Selector::Value.new("--f", "j"), U::Selector::Value.new("--f", "j")],
      "Selector::Present (src/spec/output.rs:118)" => [U::Selector::Present.new("--f"), U::Selector::Present.new("--f")],
      "SpecAdmonition (src/spec/admonition.rs:12)" => [U::SpecAdmonition.note("n"), U::SpecAdmonition.note("n")],
      "Warning (src/warn.rs:14)" => [U::Warning.env("A", "B"), U::Warning.env("A", "B")],
      "SpecConfigValue (src/spec/config.rs:18)" => [Cfg::SpecConfigValue::Int.new(4), Cfg::SpecConfigValue::Int.new(4)],
      "SpecConfigType (src/spec/config_type.rs:82)" =>
        [CfgType::SpecConfigType.from_str("array<string>"), CfgType::SpecConfigType.from_str("array<string>")],
      "SourceOffset (src/miette.rs:11)" => [U::Miette::SourceOffset.from(3), U::Miette::SourceOffset.from(3)],
      "SourceSpan (src/miette.rs:20)" => [U::Miette::SourceSpan.from([3, 2]), U::Miette::SourceSpan.from([3, 2])],
    }
  end

  def test_a_type_that_derives_partial_eq_without_hash_compares_by_value_and_keeps_rubys_eql_and_hash
    derives_partial_eq_without_hash.each do |name, (first, second)|
      refute_same first, second, name
      assert_equal first, second, name
      refute first.eql?(second), name
      refute_equal first.hash, second.hash, name
      assert_nil({ first => 1 }[second], name)
      assert first.eql?(first), name
      assert_equal first.hash, first.hash, name
    end
  end

  # Each is built alike and derives no `PartialEq`, so Rust code cannot
  # compare two.
  private def derives_no_partial_eq
    {
      "TokenRole::Command (src/parse.rs:317)" => [P::TokenRole::Command.new("b"), P::TokenRole::Command.new("b")],
      "TokenRole::Flag (src/parse.rs:317)" => [P::TokenRole::Flag.new("f", "-f", false), P::TokenRole::Flag.new("f", "-f", false)],
      "ParseValue::Bool (src/parse.rs:526)" => [P::ParseValue::Bool.new(true), P::ParseValue::Bool.new(true)],
      "ParseValue::String (src/parse.rs:526)" => [P::ParseValue::String.new("x"), P::ParseValue::String.new("x")],
      "GoOptions (src/go/mod.rs:51)" => [U::Go::GoOptions.new(package: "p"), U::Go::GoOptions.new(package: "p")],
      "SdkOptions (src/sdk/mod.rs:22)" =>
        [U::Sdk::SdkOptions.new(U::Sdk::SdkLanguage::Python, nil, nil), U::Sdk::SdkOptions.new(U::Sdk::SdkLanguage::Python, nil, nil)],
      "SdkFile (src/sdk/mod.rs:34)" => [U::Sdk::SdkFile.new("a", "x"), U::Sdk::SdkFile.new("a", "x")],
      "SdkOutput (src/sdk/mod.rs:29)" => [U::Sdk::SdkOutput.new([]), U::Sdk::SdkOutput.new([])],
    }
  end

  def test_a_type_that_derives_no_partial_eq_compares_by_identity
    derives_no_partial_eq.each do |name, (first, second)|
      refute_same first, second, name
      refute_equal first, second, name
      refute first.eql?(second), name
      refute_equal first.hash, second.hash, name
      assert_equal first, first, name
      assert first.eql?(first), name
      assert_equal first.hash, first.hash, name
    end
  end

  # usage derives `PartialEq`, `Eq`, and (by hand) `Hash` for SpecFlag and
  # SpecArg (src/spec/flag.rs:1649-1657, src/spec/arg.rs:1172-1181), which
  # compare by name, so all three follow the crate.
  def test_a_type_with_a_hash_compares_eql_and_hashes_by_value
    one = U::SpecFlag.from_str("-f --force")
    other = U::SpecFlag.from_str("--force")

    assert_equal one, other
    assert one.eql?(other)
    assert_equal one.hash, other.hash
  end
end
