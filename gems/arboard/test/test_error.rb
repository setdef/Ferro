# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# One exception class per arboard error variant, each with arboard's
# Display text (src/common.rs:14-65).
class TestError < Minitest::Test
  include ClipboardSuite

  VARIANTS = {
    ContentNotAvailable: NOT_AVAILABLE,
    ClipboardNotSupported: NOT_SUPPORTED,
    ClipboardOccupied: OCCUPIED,
    ConversionFailure: CONVERSION_FAILURE,
  }.freeze

  def test_error_is_a_standard_error
    assert_operator Ferro::Arboard::Error, :<, StandardError
  end

  def test_each_variant_is_an_error_with_arboards_message
    VARIANTS.each do |name, message|
      klass = Ferro::Arboard::Error.const_get(name)

      assert_operator klass, :<, Ferro::Arboard::Error
      assert_equal message, klass.new.message
      assert_equal "custom", klass.new("custom").message
    end
  end

  def test_unknown_carries_its_description
    error = Ferro::Arboard::Error::Unknown.new("pasteboard unavailable")

    assert_operator Ferro::Arboard::Error::Unknown, :<, Ferro::Arboard::Error
    assert_equal "pasteboard unavailable", error.description
    assert_equal "Unknown error while interacting with the clipboard: pasteboard unavailable", error.message
  end

  # arboard's Unknown has no default for its field (src/common.rs:52).
  def test_unknown_requires_its_description
    assert_raises(ArgumentError) { Ferro::Arboard::Error::Unknown.new }
  end

  # arboard's Unknown has a named field, so a pattern names it as Rust's
  # does, `Unknown { description }` (docs/contributors/design/translation.md).
  def test_unknown_matches_by_the_name_of_its_field
    error = Ferro::Arboard::Error::Unknown.new("pasteboard unavailable")

    case error
    in Ferro::Arboard::Error::Unknown(description:)
      assert_equal "pasteboard unavailable", description
    end
    assert_equal({ description: "pasteboard unavailable" }, error.deconstruct_keys(nil))
    assert_equal({ description: "pasteboard unavailable" }, error.deconstruct_keys([:description]))
    refute_respond_to error, :deconstruct
  end

  def test_the_variants_are_exactly_arboards
    assert_equal %i[ClipboardNotSupported ClipboardOccupied ContentNotAvailable ConversionFailure Unknown],
      Ferro::Arboard::Error.constants.sort
  end
end
