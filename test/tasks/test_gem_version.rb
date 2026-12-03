# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

require "test_helper"
require_relative "../../tasks/gem_version"

# Tests how versions are read and written: SemVer, which Ferro writes, and
# the RubyGems form older tags use.
class TestGemVersion < Minitest::Test
  def test_hyphenated_input_must_be_exact_semver
    ["1.0-beta.1", "1-beta.1", "1.0.0-beta.01", "01.0.0-beta.1", "1.0.0-beta.1.00", "1.0.0-1"].each do |text|
      assert_raises(ArgumentError, text) { GemVersion.parse(text) }
    end
    assert_equal "1.0.0-beta.1.0a", GemVersion.parse("1.0.0-beta.1.0a").to_s
    assert_equal "1.0.0-beta.0", GemVersion.parse("1.0.0-beta.0").to_s
  end

  def test_dotted_versions_round_trip_as_written
    %w[0.1.0.pre.4 1.0.0.beta1 1.0.0.beta.01 1.0 0.1.0].each do |text|
      assert_equal text, GemVersion.parse(text).to_s
    end
  end

  def test_to_s_writes_the_form_it_was_given
    assert_equal "1.0.0-beta.1", GemVersion.parse("1.0.0-beta.1").to_s
    assert_equal "0.1.0.pre.4", GemVersion.parse("0.1.0.pre.4").to_s
    assert_equal "0.1.0", GemVersion.parse("0.1.0").to_s
  end

  def test_rubygems_and_cargo_spell_the_other_forms
    assert_equal "1.0.0.pre.beta.1", GemVersion.parse("1.0.0-beta.1").rubygems
    assert_equal "0.2.0.pre.pre.1", GemVersion.parse("0.2.0-pre.1").rubygems
    assert_equal "1.0.0-beta.1", GemVersion.parse("1.0.0.beta.1").cargo
    assert_equal "0.1.0.pre.4", GemVersion.parse("0.1.0.pre.4").rubygems
  end

  def test_versions_order_as_rubygems_orders_them_across_forms
    assert_operator GemVersion.parse("0.1.0-pre.5"), :<, GemVersion.parse("0.1.0.pre.4")
    assert_operator GemVersion.parse("0.2.0-pre.1"), :>, GemVersion.parse("0.1.0.pre.4")
    assert_operator GemVersion.parse("0.1.0-pre.10"), :>, GemVersion.parse("0.1.0-pre.9")
    assert_operator GemVersion.parse("1.0.0-beta.1"), :>, GemVersion.parse("0.1.0.pre.4")
    assert_operator GemVersion.parse("1.0.0"), :>, GemVersion.parse("1.0.0-rc.1")
    assert_operator GemVersion.parse("1.0.0-rc.1"), :>, GemVersion.parse("1.0.0-beta.2")
  end

  def test_bad_input_is_refused
    assert_raises(ArgumentError) { GemVersion.parse("0.1.0-2") }
    assert_raises(ArgumentError) { GemVersion.parse("0.1.0-pre-2") }
    assert_raises(ArgumentError) { GemVersion.parse("0.1.0-pre+build") }
    assert_raises(ArgumentError) { GemVersion.parse("1.2.3.4") }
    assert_raises(ArgumentError) { GemVersion.parse("soon") }
  end

  def test_versions_order_as_rubygems_orders_them
    assert_operator GemVersion.parse("0.1.0.pre.10"), :>, GemVersion.parse("0.1.0.pre.9")
    assert_operator GemVersion.parse("0.1.0"), :>, GemVersion.parse("0.1.0.pre.9")
  end

  def test_cargo_spells_a_prerelease_with_a_hyphen
    assert_equal "0.1.0-pre.2", GemVersion.parse("0.1.0.pre.2").cargo
    assert_equal "0.1.0-pre.2", GemVersion.parse("0.1.0-pre.2").cargo
    assert_equal "0.1.0", GemVersion.parse("0.1").cargo
  end
end
