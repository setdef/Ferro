# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0 OR Zlib
#++

require "test_helper"

# HandleError's two variants, with the crate's texts (raw-window-handle 0.6.2
# src/lib.rs:347-391), which a Rust test in ferro_raw_window_handle_core pins.
class TestHandleError < Minitest::Test
  include HandleSuite

  TEXTS = {
    RWH::HandleError::NotSupported => "the underlying handle cannot be represented using the types in this crate",
    RWH::HandleError::Unavailable => "the underlying handle is not available",
  }.freeze

  def test_each_variant_has_the_crates_text
    TEXTS.each do |variant, text|
      error = assert_raises(RWH::HandleError) { raise variant }

      assert_instance_of variant, error
      assert_equal text, error.message
      assert_equal variant.name.split("::").last, error.debug
      assert_nil error.source
    end
  end

  def test_a_message_of_your_own_replaces_the_text
    assert_equal "hidden", RWH::HandleError::Unavailable.new("hidden").message
  end

  def test_description_warns_and_answers_stds_default
    before = Warning[:deprecated]
    Warning[:deprecated] = true
    text = nil
    _, warning = capture_io { text = RWH::HandleError::Unavailable.new.description }

    assert_equal "description() is deprecated; use Display", text
    assert_match(/#description is deprecated/, warning)
  ensure
    Warning[:deprecated] = before
  end

  def test_the_class_the_variants_share_is_no_error_of_the_crates
    error = assert_raises(TypeError) { RWH::HandleError.new.debug }

    assert_equal "Ferro::RawWindowHandle::HandleError is no variant of raw-window-handle's HandleError", error.message
  end
end
