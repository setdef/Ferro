# frozen_string_literal: true

require "test_helper"
require "rake"
require_relative "../../tasks/ferro_gems"

# Tests how tasks/precompiled.rake wires each gem's precompiled build: a
# gem that needs another depends on it at an exact version, so its build
# builds that gem's precompiled gem first, to compile with it installed.
class TestPrecompiledTasks < Minitest::Test
  def setup
    @application = Rake.application
    Rake.application = Rake::Application.new
    load File.expand_path("../../tasks/precompiled.rake", __dir__)
  end

  def teardown
    Rake.application = @application
  end

  def test_ferro_rb_sys_s_build_builds_ferro_std_s_first
    assert_equal ["package:native:std"], Rake::Task["package:native:rb_sys"].prerequisite_tasks.map(&:name)
  end

  def test_a_gem_that_needs_none_builds_only_itself
    assert_empty Rake::Task["package:native:std"].prerequisite_tasks
  end
end
