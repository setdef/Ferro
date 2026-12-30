# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# An exception raised for one of notify-rust's errors keeps the error itself, in
# a native object, for another gem's extension to take back
# (gems/notify_rust/docs/contributors/design.md, "Errors in another gem"). Ruby
# code does with the exception what it does with any other: copies it, compares
# it, writes it with Marshal, and passes it to another Ractor. Each test runs in
# a child, since on Windows a Ractor may hang in this process (test_ractor.rb).
# test_sharing.rb shows the error going back.
class TestKeptError < Minitest::Test
  include NotifySuite

  NotifyRust = Ferro::NotifyRust

  # Raises an error of notify-rust's, which every build has, and answers it.
  RAISED = <<~RUBY
    error = begin
      Ferro::NotifyRust::Hint.const_get(:URGENCY).try_from("urgent")
    rescue Ferro::NotifyRust::Error => e
      e
    end
    parts = -> (each) { [each.class.name, each.message, each.debug, each.backtrace] }
  RUBY

  def test_the_exception_keeps_an_error_of_notify_rusts
    kept, frozen = in_child(<<~RUBY).first
      #{RAISED}
      kept = error.instance_variable_get(:@kept)
      [kept.class.name, kept.frozen?]
    RUBY

    assert_equal "Ferro::NotifyRust::Native::Kept", kept
    assert frozen
  end

  def test_marshal_writes_and_loads_the_exception
    same, equal = in_child(<<~RUBY).first
      #{RAISED}
      loaded = Marshal.load(Marshal.dump(error))
      [parts.(loaded) == parts.(error), loaded == error]
    RUBY

    assert same
    assert equal
  end

  def test_a_copy_reads_and_compares_as_the_exception_does
    outcome = in_child(<<~RUBY).first
      #{RAISED}
      [error.dup, error.clone, error.clone(freeze: true)].map do |copy|
        [parts.(copy) == parts.(error), copy == error, copy.inspect == error.inspect, copy.full_message == error.full_message]
      end.uniq
    RUBY

    assert_equal [[true] * 4], outcome
  end

  def test_inspect_shows_the_class_and_the_message_alone
    text = in_child("#{RAISED}\nerror.inspect").first

    assert_equal %q(#<Ferro::NotifyRust::Error::Conversion: Conversion Error: invalid input "urgent">), text
  end

  # The one notify-rust's error raised, one that Marshal loaded, and one of each
  # that is frozen. Ruby 4.0 leaves the backtrace of a raised exception behind.
  def test_the_exception_reaches_another_ractor
    outcome = in_child(<<~RUBY).first
      #{RAISED}
      loaded = Marshal.load(Marshal.dump(error))
      [error, loaded, error.dup.freeze, loaded.dup.freeze].map do |each|
        Ractor.new(each) { |sent| [sent.class.name, sent.message, sent.debug] }.value == parts.(each).first(3)
      end.uniq
    RUBY

    assert_equal [true], outcome
  end

  def test_another_ractor_hands_the_exception_back
    outcome = in_child(<<~RUBY).first
      #{RAISED}
      sent = Ractor.new do
        Ferro::NotifyRust::Hint.const_get(:URGENCY).try_from("urgent")
      rescue Ferro::NotifyRust::Error => met
        met
      end.value
      [sent.class == error.class, sent.message == error.message, sent.debug == error.debug]
    RUBY

    assert_equal [true] * 3, outcome
  end

  # A panic is no error of notify-rust's, and Ruby code's exception was raised
  # for none.
  def test_an_exception_of_no_error_of_notify_rusts_keeps_none
    refute NotifyRust::Error.new("notify-rust panicked: boom").instance_variable_defined?(:@kept)
    refute NotifyRust::Error::Conversion.new("x").instance_variable_defined?(:@kept)
  end
end
