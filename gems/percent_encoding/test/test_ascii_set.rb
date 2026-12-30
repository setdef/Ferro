# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

#--
# SPDX-SnippetBegin
# SPDX-License-Identifier: MIT OR Apache-2.0
# SPDX-SnippetCopyrightText: 2013-2016 The rust-url developers
# SPDX-SnippetComment: add_op, not_op, union, and complement ported from
#   percent-encoding 2.3.2 src/ascii_set.rs:172-213
#++

# percent-encoding's AsciiSet, its sets, and the crate's own tests of them
# (src/ascii_set.rs:172-213). A set has no method that says whether it
# holds a byte (the crate's contains is pub(crate)), so the tests compare
# sets, and read the crate's Debug text.
class TestAsciiSet < Minitest::Test
  AsciiSet = Ferro::PercentEncoding::AsciiSet
  CONTROLS = Ferro::PercentEncoding::CONTROLS
  NON_ALPHANUMERIC = Ferro::PercentEncoding::NON_ALPHANUMERIC
  EMPTY = AsciiSet::EMPTY

  def test_add_op
    left = EMPTY.add("A".ord)
    right = EMPTY.add("B".ord)

    assert_equal EMPTY.add("A".ord).add("B".ord), left + right
  end

  # The crate's test reads contains, which is pub(crate); a set holds a
  # byte exactly when adding it changes nothing.
  def test_not_op
    set = EMPTY.add("A".ord).add("B".ord)
    not_set = !set

    refute_equal not_set, not_set.add("A".ord)
    assert_equal not_set, not_set.add("C".ord)
  end

  def test_union
    union = EMPTY.add("A".ord).union(EMPTY.add("B".ord))

    assert_equal EMPTY.add("A".ord).add("B".ord), union
  end

  def test_complement
    both = EMPTY.add("A".ord).add("B".ord)
    complement = both.complement

    assert_equal both, complement.complement
    assert_equal complement, !both
    assert_equal "AsciiSet { mask: [4294967295, 4294967295, 4294967289, 4294967295] }", complement.debug
  end
end

#--
# SPDX-SnippetEnd
#++

# What the gem adds around the crate's sets: the constants, Ruby's
# equality and copies, and the bytes the crate would panic on.
class TestAsciiSetInRuby < Minitest::Test
  include PercentEncodingSuite

  AsciiSet = Ferro::PercentEncoding::AsciiSet
  CONTROLS = Ferro::PercentEncoding::CONTROLS
  NON_ALPHANUMERIC = Ferro::PercentEncoding::NON_ALPHANUMERIC
  EMPTY = AsciiSet::EMPTY

  def test_the_crate_s_sets_debug_as_the_crate_has_them
    assert_equal "AsciiSet { mask: [0, 0, 0, 0] }", EMPTY.debug
    assert_equal "AsciiSet { mask: [4294967295, 0, 0, 2147483648] }", CONTROLS.debug
    assert_equal "AsciiSet { mask: [4294967295, 4227923967, 4160749569, 4160749569] }", NON_ALPHANUMERIC.debug
  end

  def test_remove_takes_a_byte_out
    assert_equal "AsciiSet { mask: [4294967295, 0, 0, 0] }", CONTROLS.remove(0x7F).debug
    assert_equal CONTROLS, CONTROLS.remove(" ".ord)
  end

  def test_a_set_equals_one_with_the_same_bytes_and_nothing_else
    assert_equal CONTROLS, EMPTY.union(CONTROLS)
    refute_equal CONTROLS, EMPTY
    refute_equal CONTROLS, CONTROLS.debug
    refute CONTROLS.eql?(EMPTY.union(CONTROLS))
  end

  def test_every_set_is_frozen_and_shareable
    [EMPTY, CONTROLS, NON_ALPHANUMERIC, CONTROLS.add(32), !CONTROLS].each do |set|
      assert_predicate set, :frozen?
      assert Ractor.shareable?(set)
    end
  end

  def test_a_set_can_t_be_copied_or_made
    assert_raises(TypeError) { CONTROLS.dup }
    assert_raises(TypeError) { CONTROLS.clone }
    assert_raises(NoMethodError) { AsciiSet.new }
  end

  def test_a_byte_past_ascii_is_refused_with_the_crate_s_panic_text
    error = assert_raises(IndexError) { EMPTY.add(0x80) }
    assert_equal "index out of bounds: the len is 4 but the index is 4", error.message
    error = assert_raises(IndexError) { CONTROLS.remove(0xFF) }
    assert_equal "index out of bounds: the len is 4 but the index is 7", error.message
  end

  # The hook calls the crate with no check first, in the repository's build
  # alone (Cargo.toml, test-hooks).
  def test_the_refusal_is_what_the_crate_panics_with
    hooks = Ferro::PercentEncoding.const_get(:Native)

    (0..0xFF).each do |byte|
      %w[add remove].each do |operation|
        panic = hooks.__send__(:ascii_set_panic, operation == "add", byte)
        if byte < 0x80
          assert_nil panic
        else
          error = assert_raises(IndexError) { EMPTY.public_send(operation, byte) }
          assert_equal panic, error.message
        end
      end
    end
  end

  # No input is known to panic the crate past the refusals, so the hook
  # makes the crate's one panic under the guard every call runs under, in
  # the repository's build alone (Cargo.toml, test-hooks).
  def test_a_panic_in_the_crate_raises_a_runtime_error_that_says_so
    hooks = Ferro::PercentEncoding.const_get(:Native)

    error = assert_raises(RuntimeError) { hooks.__send__(:ascii_set_add_unrefused, 0x80) }

    assert_equal "percent-encoding panicked: index out of bounds: the len is 4 but the index is 4", error.message
    assert_nil hooks.__send__(:ascii_set_add_unrefused, 0x7F)
  end

  def test_a_value_no_u8_holds_is_a_range_error_and_another_class_a_type_error
    assert_raises(RangeError) { EMPTY.add(256) }
    assert_raises(RangeError) { EMPTY.add(-1) }
    assert_raises(TypeError) { EMPTY.add("a") }
    assert_raises(TypeError) { EMPTY.union(CONTROLS.debug) }
    assert_raises(TypeError) { EMPTY + nil }
  end

  def test_another_ractor_uses_a_shared_set
    printed, errors, status = in_child(<<~RUBY)
      require "ferro/percent_encoding"
      set = Ractor.new(Ferro::PercentEncoding::CONTROLS) { |controls| controls.add(32).debug }.value
      print set
    RUBY

    assert_predicate status, :success?, errors
    assert_equal "AsciiSet { mask: [4294967295, 1, 0, 2147483648] }", printed
  end
end
