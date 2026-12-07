# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

require "test_helper"
require_relative "../../tasks/option_set_check"

# Tests how CI's options job runs a system's option sets together
# (OptionSetCheck.run_all), with checks that only record what they are
# asked, in place of builds.
class TestOptionSetCheck < Minitest::Test
  # A check that records its start and its end in a log shared by all of
  # them, and fails where it is told to.
  class Recording
    attr_reader :label

    def initialize(label, log, fails_at: nil)
      @label = label
      @log = log
      @fails_at = fails_at
    end

    def start(head)
      @log << "start #{label} at #{head}"
      raise Beside::Failure, "#{label} did not start" if @fails_at == :start
    end

    def finish(out: $stdout)
      @log << "finish #{label}"
      out.puts "#{label} printed"
      raise Beside::Failure, "#{label} failed" if @fails_at == :finish
    end
  end

  def setup
    @log = []
  end

  private def checks(*labels, fails: {})
    labels.map { |label| Recording.new(label, @log, fails_at: fails[label]) }
  end

  def test_each_set_starts_at_the_commit_and_finishes
    OptionSetCheck.run_all(checks("a:x"), "abc123", at_once: 3, out: StringIO.new)

    assert_equal ["start a:x at abc123", "finish a:x"], @log
  end

  # Sets build in checkouts of their own, so a runner builds only as many
  # as it can hold: the next group starts once the one before has ended.
  def test_no_more_than_the_limit_build_together
    OptionSetCheck.run_all(checks("a:x", "a:y", "b:x", "c:x", "c:y"), "abc123", at_once: 2, out: StringIO.new)

    assert_equal [
      "start a:x at abc123",
      "start a:y at abc123",
      "finish a:x",
      "finish a:y",
      "start b:x at abc123",
      "start c:x at abc123",
      "finish b:x",
      "finish c:x",
      "start c:y at abc123",
      "finish c:y",
    ], @log
  end

  def test_the_output_of_each_set_goes_to_the_given_stream
    out = StringIO.new
    OptionSetCheck.run_all(checks("a:x", "b:x"), "abc123", at_once: 2, out:)

    assert_equal "a:x printed\nb:x printed\n", out.string
  end

  # A set that fails shows nothing about the others, so each is checked
  # and the failures come together.
  def test_a_failing_set_does_not_stop_the_others_and_every_failure_is_raised
    error = assert_raises(Beside::Failure) do
      OptionSetCheck.run_all(checks("a:x", "a:y", "b:x", fails: { "a:x" => :finish, "b:x" => :finish }), "abc123", at_once: 2, out: StringIO.new)
    end

    assert_equal "a:x failed; b:x failed", error.message
    assert_includes @log, "finish a:y"
  end

  # A set whose checkout failed has nothing running to wait for.
  def test_a_set_that_does_not_start_is_not_finished
    error = assert_raises(Beside::Failure) do
      OptionSetCheck.run_all(checks("a:x", "a:y", fails: { "a:x" => :start }), "abc123", at_once: 2, out: StringIO.new)
    end

    assert_equal "a:x did not start", error.message
    assert_equal ["start a:x at abc123", "start a:y at abc123", "finish a:y"], @log
  end
end
