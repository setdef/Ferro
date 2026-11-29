# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

require "test_helper"
require "json"
require "open3"
require "rbconfig"
require_relative "../../tasks/impact"

# Tests the tasks the pre-push hook runs (doc/contributors/design/gate.md, "What a push can affect") against the real
# Rakefile: that the gate is Impact::CHECKS, that every task a selection
# names exists for every gem, that a gem's selection reaches each of that
# gem's tasks the whole gate reaches, and that gate:affected and
# test:affected run what Impact chooses. One child rake loads the Rakefile
# for every test, since a load takes seconds on Windows.
class TestGateAffected < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)

  # Loads the Rakefile, answers each question below, and prints the
  # answers as JSON. Every task but the two under test then records its
  # name when it runs, in place of its prerequisites and its work.
  CHILD = <<~'RUBY'
    require "rake"
    require "json"
    require "set"
    Rake.application.init("rake", [])
    Rake.application.load_rakefile

    reached = lambda do |names|
      seen = Set.new
      queue = names.dup
      until queue.empty?
        task = Rake::Task[queue.shift]
        next unless seen.add?(task.name)

        queue.concat(task.prerequisite_tasks.map(&:name))
      end
      seen
    end
    mine = ->(names, gem) { names.select { |name| (name.split(":") & [gem.short_name, gem.extension_name]).any? }.sort }

    answers = {}
    answers["default"] = Rake::Task["default"].prerequisites.dup
    answers["missing"] = FERRO_GEMS.flat_map do |gem|
      Impact.new(paths: ["#{gem.dir}/x"], gems: FERRO_GEMS).tasks.reject { |name| Rake::Task.task_defined?(name) }
    end
    whole = reached.call(["default"])
    answers["unreached"] = FERRO_GEMS.to_h do |gem|
      selection = reached.call(Impact.new(paths: ["#{gem.dir}/x"], gems: FERRO_GEMS).tasks)
      [gem.short_name, mine.call(whole, gem) - mine.call(selection, gem)]
    end

    ran = []
    Rake::Task.tasks.each do |task|
      next if %w[gate:affected test:affected].include?(task.name)

      task.clear_prerequisites.clear_actions
      task.enhance { ran << task.name }
    end
    %w[gate:affected test:affected].each do |name|
      [[], ["HEAD"]].each do |args|
        ran.clear
        Rake::Task.tasks.each(&:reenable)
        Rake::Task[name].invoke(*args)
        answers["#{name}[#{args.join}]"] = ran.dup
      end
    end
    print "\n", JSON.generate(answers)
  RUBY

  def self.answers
    @answers ||= begin
      output, errors, status = Open3.capture3(RbConfig.ruby, "-e", CHILD, chdir: ROOT)
      raise "the child rake failed: #{errors}" unless status.success?

      JSON.parse(output.rpartition("\n").last)
    end
  end

  private def answers
    self.class.answers
  end

  def test_the_gate_runs_the_desktop_tests_and_each_check_impact_knows
    assert_equal ["test:allow_desktop", *Impact::CHECKS.keys], answers.fetch("default")
  end

  def test_every_task_a_selection_names_exists_for_every_gem
    assert_empty answers.fetch("missing")
  end

  # A task of one gem's that the whole gate runs, and a selection of that
  # gem does not, is a check the pre-push gate would skip.
  def test_a_gem_s_selection_reaches_every_task_of_that_gem_the_whole_gate_reaches
    answers.fetch("unreached").each { |gem, tasks| assert_empty tasks, gem }
  end

  def test_with_no_base_gate_affected_runs_the_whole_gate
    assert_equal %w[test:allow_desktop default], answers.fetch("gate:affected[]")
  end

  # The commit checked out changes nothing since itself, so only the
  # checks no gem owns run.
  def test_with_a_base_gate_affected_runs_the_selection_after_allowing_the_desktop_tests
    assert_equal ["test:allow_desktop", *Impact::WHOLE], answers.fetch("gate:affected[HEAD]")
  end

  def test_test_affected_runs_rake_test_or_the_selection_s_tests_and_leaves_the_desktop_alone
    assert_equal %w[test], answers.fetch("test:affected[]")
    assert_equal %w[test:tooling], answers.fetch("test:affected[HEAD]")
  end
end
