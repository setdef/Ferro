# frozen_string_literal: true

require "test_helper"
require "rake"
require "steep"
require_relative "../../tasks/ferro_gems"
require_relative "../../tasks/steep_output"

# Tests that one gem's Steep task has Steep load the signatures of that gem
# and the gems it needs alone, and check the same files with the same
# settings as it would with every gem's target.
class TestSteepfile < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)

  # The Steepfile's project, as Steep reads it with FERRO_STEEP_GEM set to
  # +name+, or unset.
  def self.project(name)
    before = ENV.fetch("FERRO_STEEP_GEM", nil)
    ENV["FERRO_STEEP_GEM"] = name
    path = File.join(ROOT, "Steepfile")
    Steep::Project.new(steepfile_path: Pathname(path)).tap do |project|
      Steep::Project::DSL.parse(project, File.read(path), filename: path)
    end
  ensure
    ENV["FERRO_STEEP_GEM"] = before
  end

  # What Steep checks for the target +name+ of +project+: the files the
  # target and no earlier one takes, which are the ones `--group` checks, and
  # the settings it checks them with.
  def self.checked(project, name)
    files = Steep::Server::TargetGroupFiles.new(project)
    project.targets.each { |target| paths(project, target).each { |path| files.add_path(path) } }
    target = project.targets.find { |each| each.name == name.to_sym }
    {
      sources: files.source_paths.each_group_path(target).map { |path, _| path.to_s }.sort,
      signatures: files.signature_paths.each_group_path(target).map { |path, _| path.to_s }.sort,
      libraries: target.options.libraries,
      ignored_signatures: target.signature_pattern.ignores,
      diagnostics: target.code_diagnostics_config,
    }
  end

  # The files +target+'s patterns find. Every project asks for the same
  # patterns' files, and finding them again for each one takes long enough
  # under the gate's load to near the watchdog's limit.
  def self.paths(project, target)
    patterns = [target.source_pattern, target.signature_pattern].map { |pattern| [pattern.patterns, pattern.ignores] }
    (@paths ||= {})[patterns] ||= Steep::Services::FileLoader.new(base_dir: project.base_dir).each_path_in_target(target).to_a
  end

  def test_one_gem_s_project_has_targets_for_it_and_the_gems_it_needs_alone
    FERRO_GEMS.each do |gem|
      names = self.class.project(gem.short_name).targets.map { |target| target.name.to_s }

      assert_equal (FERRO_GEMS & gem.with_needed).map(&:short_name), names, gem.name
    end
  end

  def self.whole
    @whole ||= project(nil)
  end

  def test_the_whole_project_has_a_target_for_each_gem
    assert_equal FERRO_GEMS.map(&:short_name), self.class.whole.targets.map { |target| target.name.to_s }
  end

  # One test for each gem, since all of them in one would take most of the
  # watchdog's limit under the gate's load.
  FERRO_GEMS.each do |gem|
    define_method("test_#{gem.short_name}_s_project_checks_what_the_whole_project_checks_for_it") do
      expected = self.class.checked(self.class.whole, gem.short_name)

      refute_empty expected.fetch(:sources)
      assert_equal expected, self.class.checked(self.class.project(gem.short_name), gem.short_name)
    end
  end

  def test_a_name_no_gem_has_is_refused
    assert_raises(KeyError) { self.class.project("nothing") }
  end

  # The variable each Steep run of tasks/rbs.rake's +task+ gets.
  private def steep_environment(task)
    application = Rake.application
    Rake.application = Rake::Application.new
    load File.join(ROOT, "tasks/rbs.rake")
    given = []
    original = SteepOutput.method(:run!)
    SteepOutput.define_singleton_method(:run!) { |*, env: {}, **| given << env }
    Rake::Task[task].invoke
    given
  ensure
    SteepOutput.define_singleton_method(:run!, original) if original
    Rake.application = application
  end

  def test_a_gem_s_task_narrows_the_project_to_it
    assert_equal [{ "FERRO_STEEP_GEM" => "url" }], steep_environment("steep:url")
  end

  # A variable left in a shell would narrow the whole check to one gem.
  def test_the_whole_check_takes_every_target_whatever_the_shell_sets
    assert_equal [{ "FERRO_STEEP_GEM" => nil }], steep_environment("steep:check")
  end
end
