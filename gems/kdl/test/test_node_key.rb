# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: Apache-2.0
#++

require "test_helper"

# NodeKey: the crate's two variants, the conversions into them, and its
# derived PartialEq and Eq without Hash
# (docs/contributors/design/translation.md, "Equality and copies").
class TestNodeKey < Minitest::Test
  include KdlSuite

  NodeKey = Ferro::Kdl::NodeKey
  Key = NodeKey::Key
  Index = NodeKey::Index
  Identifier = Ferro::Kdl::KdlIdentifier

  USIZE_MAX = (2 ** 64) - 1

  def key(text)
    Key.new(Identifier.from(text))
  end

  def test_a_key_holds_a_frozen_copy_of_its_identifier
    identifier = Identifier.from("a")
    node_key = Key.new(identifier)
    identifier.set_value("b")

    assert_predicate node_key, :frozen?
    assert_equal [Identifier.from("a")], node_key.deconstruct
    assert_equal [Identifier.from("a")], node_key.to_a
    assert_predicate node_key.to_a.first, :frozen?
    refute_same identifier, node_key.to_a.first
    assert_raises(FrozenError) { node_key.to_a.first.set_value("c") }
  end

  def test_a_key_takes_an_identifier_only
    ["a", 1, nil, :a, [Identifier.from("a")]].each do |wrong|
      assert_raises(TypeError, wrong.inspect) { Key.new(wrong) }
    end
  end

  def test_an_index_holds_a_usize
    assert_equal [2], Index.new(2).to_a
    assert_equal [0], Index.new(0).deconstruct
    assert_equal [USIZE_MAX], Index.new(USIZE_MAX).to_a
    assert_predicate Index.new(2), :frozen?
  end

  def test_an_index_refuses_what_is_not_a_usize
    [-1, USIZE_MAX + 1, 2 ** 100].each { |wrong| assert_raises(RangeError, wrong.to_s) { Index.new(wrong) } }
    [1.5, "1", nil, :a, 1r].each { |wrong| assert_raises(TypeError, wrong.inspect) { Index.new(wrong) } }
  end

  def test_each_variant_is_a_node_key
    assert_kind_of NodeKey, key("a")
    assert_kind_of NodeKey, Index.new(1)
  end

  def test_keys_compare_by_variant_and_field_as_the_derive_does
    assert_equal key("a"), key("a")
    refute_equal key("a"), key("b")
    refute_equal key("a"), Index.new(0)
    assert_equal Index.new(2), Index.new(2)
    refute_equal Index.new(2), Index.new(3)
    refute_equal Index.new(2), 2
    refute_equal key("a"), "a"
    refute_equal key("a"), Identifier.from("a")
    refute_equal Index.new(0), nil
  end

  def test_a_key_compares_its_identifiers_as_the_crate_does
    parsed = Identifier.parse("a")
    spanned = Identifier.from("a")
    spanned.set_span([3, 3])

    refute_equal Key.new(parsed), key("a"), "the repr counts"
    assert_equal key("a"), Key.new(spanned), "the span does not"
  end

  def test_eql_and_hash_stay_ruby_s_since_the_crate_derives_no_hash
    one = key("a")
    other = key("a")

    assert_equal one, other
    refute one.eql?(other)
    assert one.eql?(one)
    refute_equal one.hash, other.hash
    assert_equal one.hash, one.hash
    assert_nil({ one => 1 }[other])
    assert_equal 2, [one, other].uniq.size
    refute Index.new(1).eql?(Index.new(1))
  end

  def test_from_chooses_the_variant_by_class
    assert_equal key("a"), NodeKey.from("a")
    assert_equal Index.new(2), NodeKey.from(2)
    assert_equal Index.new(0), NodeKey.from(0)
    node_key = Index.new(1)

    assert_same node_key, NodeKey.from(node_key)
    assert_equal "a", NodeKey.from("a").to_a.first.value
    assert_nil NodeKey.from("a").to_a.first.repr
  end

  def test_from_refuses_what_no_from_impl_stands_for
    [Identifier.from("a"), :a, 1.5, nil, [1], { a: 1 }, true, Object.new].each do |wrong|
      error = assert_raises(TypeError, wrong.inspect) { NodeKey.from(wrong) }

      assert_match(/no implicit conversion of .* into Ferro::Kdl::NodeKey/, error.message)
    end
    assert_raises(RangeError) { NodeKey.from(-1) }
    assert_raises(RangeError) { NodeKey.from(USIZE_MAX + 1) }
  end

  def test_debug_is_the_crates_debug_text
    assert_equal "Index(2)", Index.new(2).debug
    assert_equal %(Key(KdlIdentifier { value: "a", repr: None, span: SourceSpan { offset: SourceOffset(0), length: 0 } })),
      key("a").debug
    assert_equal %(Key(KdlIdentifier { value: "foo", repr: Some("foo"), span: SourceSpan { offset: SourceOffset(0), length: 3 } })),
      Key.new(Identifier.parse("foo")).debug
  end

  def test_a_key_matches_patterns_as_rust_does
    result = case NodeKey.from("a")
    in Index[position] then [:index, position]
    in Key[identifier] then [:key, identifier.value]
    end

    assert_equal [:key, "a"], result
  end

  def test_dup_and_clone_make_another_equal_frozen_key
    [key("a"), Index.new(1)].each do |node_key|
      [node_key.dup, node_key.clone].each do |copy|
        assert_equal node_key, copy
        refute_same node_key, copy
        assert_predicate copy, :frozen?
        assert_instance_of node_key.class, copy
      end
    end
  end

  def test_marshal_round_trips_an_index
    loaded = Marshal.load(Marshal.dump(Index.new(7)))

    assert_equal Index.new(7), loaded
    assert_predicate loaded, :frozen?
  end

  def test_a_key_is_shareable_between_ractors
    assert Ractor.shareable?(key("a"))
    assert Ractor.shareable?(Index.new(1))
  end
end
