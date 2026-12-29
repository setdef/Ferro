# frozen_string_literal: true

require "test_helper"
require_relative "../../tasks/macos_checks"

# Tests which checks CI's one macOS job runs for what a run changed
# (docs/contributors/design/gate.md, "The macOS job").
class TestMacosChecks < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)

  # MacosChecks and Impact read a gem's short name, name, folder, the gems
  # it needs, the platforms it builds on, and its option sets on each.
  FakeGem = Data.define(:short_name, :needs, :sets, :built_on) do
    def initialize(short_name:, needs: [], sets: {}, built_on: %w[linux macos windows])
      super
    end

    def built_on?(platform)
      built_on.include?(platform)
    end

    def name
      "ferro-#{short_name}"
    end

    def dir
      File.join("gems", short_name)
    end

    def option_sets_on(platform)
      sets.fetch(platform, [])
    end
  end

  GEMS = [
    FakeGem.new(short_name: "arboard"),
    FakeGem.new(short_name: "notify_rust", sets: { "macos" => %w[preview-macos-un], "linux" => %w[d] }),
  ].freeze

  private def checks(paths, reason: nil, gems: GEMS)
    MacosChecks.new(Impact.new(paths:, gems:, reason:), gems:)
  end

  def test_a_run_that_checks_every_gem_runs_each_gem_s_checks_that_differ_by_system
    subject = checks([], reason: "no gem has a base")

    assert_equal %w[
      compile:strict:arboard
      compile:strict:notify_rust
      test:arboard
      test:notify_rust
      rbs:parity:arboard
      rbs:parity:notify_rust
      rust:arboard
      rust:notify_rust
      package:check:arboard
      package:check:notify_rust
    ], subject.tasks
    assert_predicate subject, :tooling?
    assert_predicate subject, :any?
  end

  # The checks that read only what git tracks show the same on every
  # system, so the job runs none of them, nor the tooling's tests beyond
  # those MacosChecks::TOOLING names.
  def test_no_check_that_reads_only_the_checkout_runs_on_macos
    tasks = checks([], reason: "no gem has a base").tasks

    assert_empty tasks.grep(/rubocop|steep|rbs:validate|rdoc|docs:|reuse|pins|test:tooling|no_allows/)
  end

  # A gem that macOS doesn't build has no code there that takes a path of
  # its own, so a change to it alone holds no Mac, and a change to every gem
  # gives it no check beside the others'.
  def test_a_gem_that_macos_does_not_build_takes_no_check_there
    gems = [FakeGem.new(short_name: "arboard"), FakeGem.new(short_name: "rustix", built_on: %w[linux])]

    refute_predicate checks(%w[gems/rustix/lib/a.rb], gems:), :any?
    assert_empty checks([], reason: "no gem has a base", gems:).tasks.grep(/rustix/)
    refute_empty checks([], reason: "no gem has a base", gems:).tasks.grep(/arboard/)
  end

  def test_a_change_to_one_gem_runs_that_gem_s_checks
    assert_equal %w[compile:strict:arboard test:arboard rbs:parity:arboard rust:arboard package:check:arboard],
      checks(%w[gems/arboard/lib/a.rb]).tasks
  end

  def test_a_run_whose_changes_reach_no_macos_check_needs_no_mac
    subject = checks(%w[docs/contributors/design/gate.md README.md test/tasks/test_impact.rb])

    assert_empty subject.tasks
    assert_empty subject.option_sets
    refute_predicate subject, :tooling?
    refute_predicate subject, :any?
  end

  def test_a_change_to_a_file_a_macos_tooling_test_reads_runs_those_tests_alone
    subject = checks(%w[test/tasks/test_memory_limit.rb])

    assert_predicate subject, :tooling?
    assert_empty subject.tasks
    assert_predicate subject, :any?
  end

  # test:tooling:macos starts MacosChecks::TOOLING's tests with the command
  # and launcher of TestCommand.in_memory, and each test process loads the
  # watchdog, so a change to any of those files can break the run.
  def test_a_change_to_the_launcher_of_the_macos_tooling_tests_runs_them
    %w[
      tasks/ci.rake
      tasks/test_command.rb
      tasks/memory_tmpdir.rb
      tasks/test_watchdog.rb
      tasks/test_watchdog_guard.rb
      tasks/late_tests.rb
      tasks/termination.rb
    ].each do |path|
      assert_path_exists File.join(ROOT, path)
      assert_predicate checks([path]), :tooling?, path
    end
  end

  def test_the_option_sets_are_those_that_change_macos_code
    sets = checks([], reason: "no gem has a base").option_sets.map { |gem, set| "#{gem.short_name}:#{set}" }

    assert_equal %w[notify_rust:preview-macos-un], sets
    assert_empty checks(%w[gems/arboard/lib/a.rb]).option_sets
  end

  def test_each_macos_tooling_test_exists_and_reads_itself
    MacosChecks::TOOLING.each do |test, inputs|
      assert_path_exists File.join(ROOT, test)
      assert_includes inputs, test
      inputs.each { |input| assert_path_exists File.join(ROOT, input) }
    end
  end
end
