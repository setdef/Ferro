# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: Apache-2.0
#++

require "test_helper"

# kdl's offered features (doc/contributors/design/gems/kdl.md, "Cargo
# features"): each test passes in the build it runs in, the default or the
# one FERRO_OPTIONS chose, and fails if a feature leaks into a build that
# did not ask for it, or never reaches Cargo.
class TestFeatures < Minitest::Test
  include KdlSuite

  CHOSEN = ENV.fetch("FERRO_OPTIONS", "").scan(/kdl:([^,]+)/).flatten.freeze

  # The features each build has: none unless its option set adds one.
  BUILT = { nil => [], "v1" => %w[v1] }.fetch(CHOSEN.first).freeze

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

  # The kdl dependency takes neither v1 feature on its line, so a build
  # without the gem's own `v1` feature links no kdl 4.7.1.
  def test_the_manifest_forwards_v1_and_keeps_the_defaults_off
    manifest = File.read(File.join(ROOT, "ext/ferro_kdl/Cargo.toml"))
    table = manifest.lines.drop_while { |line| line.strip != "[features]" }.drop(1)
      .take_while { |line| !line.start_with?("[") }.map(&:strip).reject { |line| line.empty? || line.start_with?("#") }

    assert_equal ["default = []", 'v1 = ["kdl/v1"]'], table
  end

  def test_the_lockfile_holds_kdl_4_7_1_for_the_v1_feature
    assert_match(/^name = "kdl"\nversion = "4\.7\.1"$/, File.read(File.join(ROOT, "Cargo.lock")))
  end
end
