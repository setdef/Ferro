# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# form_urlencoded implements its Target trait for String
# (src/lib.rs:188-206), which the translation table's row for such a trait
# makes a refinement of String in a module named for the trait.
class TestTarget < Minitest::Test
  include FormUrlencodedSuite

  def test_a_string_is_a_target_where_the_trait_is_used
    printed, errors, status = in_child(<<~RUBY)
      require "ferro/form_urlencoded"
      using Ferro::FormUrlencoded::Target
      string = +"a=1"
      print string.as_mut_string.equal?(string), " ", string.finish.equal?(string)
    RUBY

    assert_predicate status, :success?, errors
    assert_equal "true true", printed
  end

  # as_mut_string takes &mut self, so a frozen String is refused, and finish
  # takes the String by value, which leaves a frozen one as it is.
  def test_a_frozen_string_lends_no_place_to_write
    printed, errors, status = in_child(<<~RUBY)
      require "ferro/form_urlencoded"
      using Ferro::FormUrlencoded::Target
      string = "a=1".freeze
      begin
        string.as_mut_string
      rescue FrozenError => e
        print e.message, "; "
      end
      print string.finish.equal?(string)
    RUBY

    assert_predicate status, :success?, errors
    assert_equal %(can't modify frozen String: "a=1"; true), printed
    refute_respond_to "", :as_mut_string
  end
end
