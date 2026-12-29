# frozen_string_literal: true

require "test_helper"
require "rake"
require "steep"
require "steep/cli"
require "stringio"
require_relative "../../tasks/ferro_gems"
require_relative "../../tasks/steep_output"

# Tests that one gem's Steep run has Steep load the signatures of that gem
# and the gems it needs alone, once, and check the same files with the same
# settings as the run over every gem checks for it, so that a run for each
# gem leaves out nothing that run checks.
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

  # What the Steep run +command+ with +env+'s variables hands its workers,
  # as Steep's own command reads its arguments and the Steepfile: each
  # target's code and signature files, under the name of each list.
  def self.asked(command, env)
    before = ENV.to_h.slice(*env.keys)
    ENV.update(env)
    params = nil
    record = Module.new do
      define_method(:run) do
        params = __send__(:build_typecheck_params, load_config)
        0
      end
    end
    check = Class.new(Steep::Drivers::Check) { include record }
    cli = Steep::CLI.new(stdout: StringIO.new, stderr: StringIO.new, stdin: StringIO.new, argv: command.drop(3))
    Dir.chdir(ROOT) { with_driver(check) { cli.run } }
    params.to_h { |list, files| [list, files.sort] }
  ensure
    env.each_key { |name| ENV[name] = before[name] }
  end

  # Runs the block with +driver+ as the class Steep's command line runs
  # <tt>steep check</tt> with.
  def self.with_driver(driver)
    original = Steep::Drivers.__send__(:remove_const, :Check)
    Steep::Drivers.const_set(:Check, driver)
    yield
  ensure
    if original
      Steep::Drivers.__send__(:remove_const, :Check)
      Steep::Drivers.const_set(:Check, original)
    end
  end

  # The files of the target +name+ among those +params+ lists.
  def self.of(params, name)
    params.transform_values { |files| files.select { |target, _| target == name } }
  end

  # What a whole run asks, once.
  def self.all_asked
    @all_asked ||= asked(%w[bundle exec steep check], { "FERRO_STEEP_GEM" => nil })
  end

  # The settings Steep checks the target +name+ of +project+ with, the
  # signatures it reads beside the target's own files among them, whether
  # the target or a group of it takes them.
  def self.settings(project, name)
    target = project.targets.find { |each| each.name == name.to_sym }
    read = [target, *target.groups].map(&:signature_pattern)
    {
      libraries: target.options.libraries,
      signatures: read.flat_map(&:patterns).sort,
      ignored_signatures: read.flat_map(&:ignores).sort,
      diagnostics: target.code_diagnostics_config,
    }
  end

  # Steep loads every target's signatures again for each target, so with a
  # target for each gem that a gem needs, the gem's run would grow with
  # their number twice over.
  def test_one_gem_s_project_has_one_target_however_many_gems_it_needs
    FERRO_GEMS.each do |gem|
      assert_equal [gem.short_name], self.class.project(gem.short_name).targets.map { |target| target.name.to_s }, gem.name
    end
  end

  def self.whole
    @whole ||= project(nil)
  end

  def test_the_whole_project_has_a_target_for_each_gem
    assert_equal FERRO_GEMS.map(&:short_name), self.class.whole.targets.map { |target| target.name.to_s }
  end

  # Steep checks each gem with the signatures and libraries that rbs
  # validate loads for it, in the whole run and in the gem's.
  def test_each_target_reads_the_signatures_and_libraries_of_the_gem_and_those_it_needs
    FERRO_GEMS.each do |gem|
      [self.class.whole, self.class.project(gem.short_name)].each do |project|
        settings = self.class.settings(project, gem.short_name)

        assert_equal gem.with_needed.map { |each| "#{each.dir}/sig" }.sort, settings.fetch(:signatures), gem.name
        assert_equal gem.sig_libraries.sort, settings.fetch(:libraries).sort, gem.name
      end
    end
  end

  # With the test below, one for each gem, since all of them in one would
  # take most of the watchdog's limit under the gate's load: the runs for
  # each gem check together what the whole run checks.
  def test_the_whole_run_checks_nothing_but_the_gems_targets
    checked = self.class.all_asked.values.flatten(1).map(&:first).uniq

    assert_empty checked - FERRO_GEMS.map(&:short_name)
  end

  FERRO_GEMS.each do |gem|
    define_method("test_#{gem.short_name}_s_run_checks_what_the_whole_run_checks_for_it") do
      command, env = SteepOutput.gem_run(gem.short_name, jobs: SteepOutput::JOBS)
      expected = self.class.of(self.class.all_asked, gem.short_name)

      refute_empty expected.fetch(:code_paths)
      assert_equal expected, self.class.asked(command, env)
      assert_equal self.class.settings(self.class.whole, gem.short_name), self.class.settings(self.class.project(gem.short_name), gem.short_name)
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
