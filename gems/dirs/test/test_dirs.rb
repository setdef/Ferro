# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# What every function answers on every system: a new String, or nil.
class TestDirs < Minitest::Test
  include DirsSuite

  def test_the_module_answers_each_of_dirss_functions
    assert_equal FUNCTIONS.sort, Dirs.singleton_methods.sort
  end

  def test_each_function_answers_a_string_or_nil
    FUNCTIONS.each do |name|
      answer = Dirs.public_send(name)

      assert answer.nil? || answer.is_a?(String), "#{name} answered #{answer.inspect}"
    end
  end

  def test_each_function_takes_no_argument
    FUNCTIONS.each do |name|
      assert_raises(ArgumentError) { Dirs.public_send(name, "alice") }
    end
  end

  # A Rust caller owns the PathBuf it gets, so each call answers a String
  # of its own that the caller may change.
  def test_each_answer_is_a_new_string_the_caller_may_change
    first = Dirs.home_dir
    second = Dirs.home_dir

    refute_predicate first, :frozen?
    refute_same first, second
    first << "/more"

    refute_equal first, Dirs.home_dir
  end
end
