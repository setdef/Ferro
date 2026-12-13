# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# Notification#hints= exists on Linux only, so the file runs there and nowhere else.
return unless NotifySuite::PLATFORM == :linux

# Notification#hints= takes an Enumerable of hints; any other argument is a
# TypeError, as every other setter's wrong argument is
# (lib/ferro/notify_rust/linux.rb:153-159 calls +hints.map+ first).
class TestHintsWriter < Minitest::Test
  include NotifySuite

  def test_a_writer_that_is_not_enumerable_raises_type_error
    notification = Ferro::NotifyRust::Notification.new

    [nil, 5, true, Object.new].each do |argument|
      error = assert_raises(TypeError, "hints = #{argument.inspect}") { notification.hints = argument }
      refute_match(/\bmap\b/, error.message)
      assert_match(/\Ano implicit conversion of (nil|TrueClass|Integer|Object) into Enumerable\z/, error.message)
    end
  end

  def test_a_set_of_hints_is_taken_as_an_array_is
    notification = Ferro::NotifyRust::Notification.new
    hint = Ferro::NotifyRust::Hint::Transient.new(true)

    notification.hints = Set[hint]

    assert_equal Set[hint], notification.hints
  end
end
