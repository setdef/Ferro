# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

using Ferro::Time::FormatDescription::SliceConversions
using Ferro::Time::FormatDescription::SliceEquality

#--
# SPDX-SnippetBegin
# SPDX-License-Identifier: MIT OR Apache-2.0
# SPDX-SnippetCopyrightText: Jacob Pratt et al.
# SPDX-SnippetComment: cases of time 0.3.55 tests/integration/format_description.rs
#++

# time's impls between format items and slices, under the refinement of
# Array that binds them (gems/time/docs/contributors/design.md,
# "Items and components"), with the cases of time's
# <tt>tests/integration/format_description.rs</tt>.
class TestSliceConversions < Minitest::Test
  include TimeSuite

  FD = Ferro::Time::FormatDescription
  B = FD::BorrowedFormatItem
  O = FD::OwnedFormatItem

  # <tt>format_description.rs:4-14</tt>, the slice half.
  def test_a_borrowed_item_that_is_no_compound_is_a_different_variant
    assert_raises(T::Error::DifferentVariant) { Array.try_from(B::StringLiteral.new("")) }
  end

  # <tt>format_description.rs:16-22</tt>.
  def test_borrowed_compound_conversions
    compound = [B::StringLiteral.new("")]
    item = B.from(compound)
    assert_equal compound, Array.try_from(item)
    assert_same item.to_a.first, Array.try_from(item)
    assert_predicate Array.try_from(item), :frozen?
  end

  # <tt>format_description.rs:24-37</tt>, the slice half.
  def test_borrowed_equality
    compound = [B::StringLiteral.new("")]
    item = B.from(compound)
    assert_equal item, compound
    assert compound == item
    refute [B::StringLiteral.new("x")] == item
    refute compound == B::StringLiteral.new("")
  end

  # <tt>format_description.rs:39-58</tt>, the Vec half.
  def test_an_owned_item_that_is_no_compound_is_a_different_variant
    assert_raises(T::Error::DifferentVariant) { Array.try_from(O::StringLiteral.new("")) }
  end

  # <tt>format_description.rs:60-67</tt>.
  def test_owned_compound_conversions
    compound = [O::StringLiteral.new("")]
    item = O.from(compound)
    vec = Array.try_from(item)
    assert_equal compound, vec
    refute_predicate vec, :frozen?
    vec << O::StringLiteral.new("more")
    assert_equal 1, item.to_a.first.length
  end

  # <tt>format_description.rs:69-95</tt>, the slice half.
  def test_owned_equality
    compound = O.from([B::StringLiteral.new("")])
    assert [O::StringLiteral.new("")] == compound
    assert_equal compound, [O::StringLiteral.new("")]
  end

  def test_anything_else_is_refused_or_rubys
    assert_raises(TypeError) { Array.try_from("[day]") }
    assert_equal [1], [1]
    refute [1] == 1
  end
end

#--
# SPDX-SnippetEnd
#++
