# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

require "test_helper"
require "open3"
require "rbconfig"
require_relative "../../tasks/test_shard"

# Tests the filter that splits a suite's tests among processes
# (docs/contributors/design/gate.md, "Checks that run beside the others"),
# on its own and on a throwaway suite run once for each shard.
class TestTestShard < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)

  METHODS = (1..13).map { |n| "test_#{n}" }.freeze

  def test_the_shards_run_every_test_once_between_them
    [1, 2, 3, 4, 7].each do |count|
      shares = (0...count).map { |index| TestShard.new(index, count).select("TestSomething", METHODS) }

      assert_equal METHODS.sort, shares.flatten.sort, "#{count} shards"
    end
  end

  # A class's tests spread over the shards, so one slow class does not
  # make one shard the slowest.
  def test_a_class_s_tests_spread_evenly_over_the_shards
    sizes = (0...4).map { |index| TestShard.new(index, 4).select("TestSomething", METHODS).size }

    assert_equal [3, 3, 3, 4], sizes.sort
  end

  # Classes of fewer tests than shards start at different shards, so the
  # first shard does not take the first test of each.
  def test_small_classes_start_at_different_shards
    firsts = %w[TestA TestB TestC TestD TestE TestF TestG TestH].map do |name|
      (0...4).find { |index| TestShard.new(index, 4).select(name, %w[test_only]).any? }
    end

    assert_operator firsts.uniq.size, :>, 1
  end

  # A class whose tests share a costly setup runs whole in one shard, so
  # only one process makes that setup.
  def test_a_whole_class_runs_every_test_in_one_shard
    whole = Class.new { def self.name = "TestWholeSomething" }
    TestShard.whole(whole)
    shares = (0...4).map { |index| TestShard.new(index, 4).select("TestWholeSomething", METHODS) }

    assert_equal [[], [], [], METHODS], shares.sort_by(&:size)
  ensure
    TestShard.whole_classes.delete("TestWholeSomething")
  end

  # A shard keeps the order Minitest gave, which may be random.
  def test_a_shard_keeps_the_order_it_was_given
    shuffled = METHODS.shuffle(random: Random.new(3))
    share = TestShard.new(0, 2).select("TestSomething", shuffled)

    assert_equal shuffled & share, share
  end

  # Each of the hook's two runs takes half the processors, in one shard
  # at least and eight at most.
  def test_the_hook_starts_a_shard_for_every_two_processors_from_one_to_eight
    assert_equal [1, 1, 2, 5, 8, 8], [1, 2, 4, 10, 16, 32].map { |processors| TestShard.beside(processors) }
  end

  def test_the_variable_reads_as_an_index_and_a_count
    shard = TestShard.parse("2/5")

    assert_equal [2, 5], [shard.index, shard.count]
    assert_nil TestShard.parse(nil)
    assert_nil TestShard.parse("")
  end

  def test_a_variable_that_names_no_shard_is_refused
    ["5/5", "-1/3", "1/0", "a/b", "1", "1/2/3"].each do |text|
      assert_raises(ArgumentError, text) { TestShard.parse(text) }
    end
  end

  private def run_suite(shard)
    script = <<~RUBY
      require "tasks/test_shard"
      TestShard.install
      require "minitest/autorun"
      class TestFixture < Minitest::Test
        #{METHODS.map { |name| "def #{name}; puts \"ran \#{name}\"; end" }.join("\n")}
      end
    RUBY
    Open3.capture2e({ TestShard::VARIABLE => shard }, RbConfig.ruby, "-I", ROOT, "-e", script, chdir: ROOT)
  end

  # The real thing: each process loads the filter, and the processes run
  # every test once between them.
  def test_processes_given_each_shard_run_every_test_once
    ran = (0...3).flat_map do |index|
      output, status = run_suite("#{index}/3")

      assert_predicate status, :success?, output
      output.scan(/ran (test_\d+)/).flatten
    end

    assert_equal METHODS.sort, ran.sort
  end

  # A suite that a test runs in a process of its own runs whole, though
  # the test's process runs one shard.
  def test_a_process_that_installs_its_shard_passes_none_on
    script = %(require "tasks/test_shard"; TestShard.install; print ENV.fetch(TestShard::VARIABLE, "none"))
    output, status = Open3.capture2e({ TestShard::VARIABLE => "1/2" }, RbConfig.ruby, "-I", ROOT, "-e", script, chdir: ROOT)

    assert_predicate status, :success?, output
    assert_equal "none", output
  end

  def test_a_process_given_no_shard_runs_every_test
    output, status = run_suite(nil)

    assert_predicate status, :success?, output
    assert_equal METHODS.sort, output.scan(/ran (test_\d+)/).flatten.sort
  end
end
