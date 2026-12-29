# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0
#++

require "test_helper"

# kdl's offered features (gems/kdl/docs/contributors/design.md, "Cargo
# features"): each test passes in the build it runs in, the default or the
# one FERRO_OPTIONS chose, and fails if a feature leaks into a build that
# did not ask for it, or never reaches Cargo.
class TestFeatures < Minitest::Test
  include KdlSuite

  CHOSEN = ENV.fetch("FERRO_OPTIONS", "").scan(/kdl:([^,]+)/).flatten.freeze

  # The features each build has: none unless its option set adds one. kdl's
  # `v1-fallback` implies `v1` (Cargo.toml:53), so the gem's does too.
  BUILT = { nil => [], "v1" => %w[v1], "v1-fallback" => %w[v1 v1-fallback] }.fetch(CHOSEN.first).freeze

  def test_features_name_the_build
    assert_equal BUILT, Kdl::FEATURES
    assert_predicate Kdl::FEATURES, :frozen?
    assert(Kdl::FEATURES.all?(&:frozen?))
  end

  # kdl's `v1` adds parse_v1 on the four types that parse
  # (src/document.rs:377-382, src/node.rs:351-356, src/entry.rs:217-222,
  # src/identifier.rs:109-114); a build without it has none.
  def test_parse_v1_needs_its_feature
    [Kdl::KdlDocument, Kdl::KdlNode, Kdl::KdlEntry, Kdl::KdlIdentifier].each do |type|
      assert_equal BUILT.include?("v1"), type.respond_to?(:parse_v1), type
    end
  end

  # `v1` also adds v1_to_v2 and v2_to_v1 on KdlDocument (src/document.rs:385,
  # :394) and ensure_v1 on KdlDocument, KdlNode, and KdlEntry
  # (src/document.rs:413, src/node.rs:373, src/entry.rs:291).
  def test_the_conversions_and_ensure_v1_need_their_feature
    built = BUILT.include?("v1")

    %i[v1_to_v2 v2_to_v1].each do |conversion|
      assert_equal built, Kdl::KdlDocument.respond_to?(conversion), conversion
    end
    [Kdl::KdlDocument, Kdl::KdlNode, Kdl::KdlEntry].each do |type|
      assert_equal built, type.method_defined?(:ensure_v1), type
    end
  end

  # An entry's autoformat of a kept format differs between the builds
  # (src/entry.rs:184-185): with `v1` it writes a string that is a plain
  # identifier without its quotes, as KDL 2 does, and without it keeps the
  # quotes it was read with.
  def test_autoformat_of_a_kept_format_follows_the_build
    entry = Kdl::KdlEntry.parse(%("foo"))
    entry.keep_format
    entry.autoformat

    assert_equal BUILT.include?("v1") ? "foo" : %("foo"), entry.to_s
  end

  # kdl's `v1-fallback` makes every `parse` try KDL 2 and then KDL 1
  # (src/document.rs:347-369, src/node.rs:338-348, src/entry.rs:204-214,
  # src/identifier.rs:97-107), and the `FromStr` of the three that call
  # `parse` does too, while KdlNode's does not (src/node.rs:812-818). So
  # in a build without it KDL 1 text is an error through both, and in one
  # with it every constructor but KdlNode.from_str reads it.
  FALLBACKS = {
    Kdl::KdlDocument => "node true",
    Kdl::KdlNode => "node true",
    Kdl::KdlEntry => "key=true",
    Kdl::KdlIdentifier => "foo#bar",
  }.freeze

  def test_parse_falls_back_to_kdl_1_only_with_v1_fallback
    FALLBACKS.each do |type, text|
      if BUILT.include?("v1-fallback")
        assert_equal type.parse_v1(text), type.parse(text), type
      else
        assert_raises(Kdl::KdlError, type.name) { type.parse(text) }
      end
    end
  end

  def test_from_str_falls_back_to_kdl_1_only_with_v1_fallback_and_never_for_a_node
    FALLBACKS.each do |type, text|
      if BUILT.include?("v1-fallback") && type != Kdl::KdlNode
        assert_equal type.parse_v1(text), type.from_str(text), type
      else
        assert_raises(Kdl::KdlError, type.name) { type.from_str(text) }
      end
    end
  end

  # De.from_str parses through the crate's `FromStr` (src/de.rs:395-399),
  # which is `parse` (src/document.rs:521-527), so it falls back to KDL 1 in
  # a build with `v1-fallback`, and raises De::Error for KDL 1 text in
  # every other.
  def test_de_from_str_falls_back_to_kdl_1_only_with_v1_fallback
    if BUILT.include?("v1-fallback")
      assert_equal({ "node" => true }, Kdl::De.from_str("node true"))
    else
      assert_raises(Kdl::De::Error) { Kdl::De.from_str("node true") }
    end
  end

  def test_kdl_2_is_read_as_kdl_2_in_every_build
    { Kdl::KdlDocument => "node #true", Kdl::KdlNode => "node #true", Kdl::KdlEntry => "key=#true" }.each do |type, text|
      assert_equal text, type.parse(text).to_s, type
      assert_equal text, type.from_str(text).to_s, type
    end
  end

  # The kdl dependency takes neither v1 feature on its line, so a build
  # without the gem's own `v1` feature links no kdl 4.7.1, and the gem's
  # `v1-fallback` turns on its `v1`, as kdl's does.
  def test_the_manifest_forwards_v1_and_v1_fallback_and_keeps_the_defaults_off
    manifest = File.read(File.join(ROOT, "ext/ferro_kdl/Cargo.toml"))
    table = manifest.lines.drop_while { |line| line.strip != "[features]" }.drop(1)
      .take_while { |line| !line.start_with?("[") }.map(&:strip).reject { |line| line.empty? || line.start_with?("#") }

    assert_equal [
      "test-hooks = []",
      "default = []",
      'v1 = ["kdl/v1", "ferro_kdl_core/v1", "dep:ferro_memchr_dylib", "dep:ferro_once_cell_dylib"]',
      'v1-fallback = ["v1", "kdl/v1-fallback", "ferro_kdl_core/v1-fallback"]',
    ], table
  end

  def test_the_lockfile_holds_kdl_4_7_1_for_the_v1_feature
    assert_match(/^name = "kdl"\nversion = "4\.7\.1"$/, File.read(File.join(ROOT, "Cargo.lock")))
  end
end
