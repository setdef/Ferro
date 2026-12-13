# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

require "test_helper"
require "prism"

# A test that holds the memory lock (TestWatchdog.exclusive_memory) starts
# a child that holds gigabytes, and its time stretches with the load of the
# machine (docs/contributors/design/gate.md, "Tests that hold gigabytes").
# The watchdog gives such a test MEMORY_ALLOWANCE times its usual limit,
# and a child that keeps a shorter limit fails first, as one of
# ferro-url's did (setdef/Ferro#480, setdef/Ferro#481). The lock hands the
# longer limit to its block, so this test finds each call in a gem's tests
# that leaves it unread.
#
# It can tell that a block reads the limit, not what the block does with
# it: a block that reads the limit and starts its child with a shorter
# one would pass.
class TestMemoryChildLimits < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)

  # The calls in +source+ that take the memory lock, as [line, problem]
  # for each one that does not take its child's usual limit and read the
  # longer one in its block.
  private def unused_limits(source)
    calls = []
    collect = lambda do |node|
      calls << node if node.is_a?(Prism::CallNode) && node.name == :exclusive_memory
      node.compact_child_nodes.each(&collect)
    end
    collect.call(Prism.parse(source).value)
    calls.filter_map { |call| [call.location.start_line, problem_with(call)] if problem_with(call) }
  end

  private def problem_with(call)
    return "does not take the child's usual limit" unless call.arguments&.arguments&.size == 1

    parameters = call.block.is_a?(Prism::BlockNode) && call.block.parameters&.parameters&.requireds
    return "does not take the longer limit as its block's parameter" unless parameters&.size == 1

    name = parameters.first.name
    reads = []
    walk = lambda do |node|
      reads << node if node.is_a?(Prism::LocalVariableReadNode) && node.name == name
      node.compact_child_nodes.each(&walk)
    end
    walk.call(call.block.body) if call.block.body
    "never reads the longer limit it takes" if reads.empty?
  end

  def test_a_call_that_ignores_the_longer_limit_is_found
    assert_equal [[1, "does not take the child's usual limit"]], unused_limits("TestWatchdog.exclusive_memory { run(40) }")
    assert_equal [[1, "does not take the longer limit as its block's parameter"]],
      unused_limits("TestWatchdog.exclusive_memory(40) { run(40) }")
    assert_equal [[2, "never reads the longer limit it takes"]],
      unused_limits("x = 1\nTestWatchdog.exclusive_memory(40) { |limit| run(40) }")
    assert_equal [[1, "never reads the longer limit it takes"]], unused_limits("TestWatchdog.exclusive_memory(40) { |limit| }")
  end

  def test_a_call_that_reads_the_longer_limit_passes
    assert_empty unused_limits("TestWatchdog.exclusive_memory(CHILD_LIMIT) { |limit| run(script, limit) }")
    assert_empty unused_limits("TestWatchdog.exclusive_memory(40) do |limit|\n  run(limit)\nend")
  end

  def test_every_gem_test_that_takes_the_memory_lock_reads_the_longer_limit
    files = Tracked.files(ROOT, "gems/*/test/**/*.rb")
    refute_empty files
    offenders = files.flat_map do |path|
      unused_limits(File.read(File.join(ROOT, path))).map { |line, problem| "#{path}:#{line} #{problem}" }
    end

    assert_empty offenders, "A test that holds the memory lock has MEMORY_ALLOWANCE times the usual limit, " \
      "and its child must have it too (docs/contributors/design/gate.md, \"Tests that hold gigabytes\")"
  end
end
