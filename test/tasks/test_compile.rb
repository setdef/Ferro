# frozen_string_literal: true

require "test_helper"
require "json"
require "open3"
require "rbconfig"
require_relative "../../tasks/test_shard"

# rb_sys's rb_sys:env:default task, shared by every extension task, set
# RB_SYS_CARGO_MANIFEST_DIR once per rake run to the first gem's crate, and
# each Makefile's ?= let that win, so the second gem compiled the first
# gem's crate and shipped a stale extension
# (docs/contributors/design/repository.md, "Builds"). This
# loads the real Rakefile, with every gem's extension task, in a child
# rake and runs the task. Every rake pays for that load, so it starts no
# process, and each task that runs Cargo on a gem asks for the gem's crates
# itself (the Rakefile's crates:<gem>).
class TestCompile < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)

  # Every test reads one child's answers, so the tests run in one shard.
  TestShard.whole(self)

  # Loads the real Rakefile once, with every gem's extension task, runs the
  # shared env task, and prints what each test below reads, as JSON: a
  # load takes seconds on Windows.
  CHILD = <<~'RUBY'
    require "rake"
    require "json"
    require "set"

    # Every way Ruby starts a process, recording the command while +spawned+
    # is an Array.
    spawned = []
    record = -> (words) { spawned&.push(words.grep(String).join(" ")) }
    Kernel.prepend(Module.new do
      %i[spawn system `].each do |name|
        define_method(name) { |*words, **options, &block| record.(words); super(*words, **options, &block) }
        private name
      end
    end)
    [[Process, :spawn], [Kernel, :spawn], [Kernel, :system], [IO, :popen]].each do |owner, name|
      owner.singleton_class.prepend(Module.new do
        define_method(name) { |*words, **options, &block| record.(words.flatten); super(*words, **options, &block) }
      end)
    end

    Rake.application.init("rake", [])
    Rake.application.load_rakefile
    loading, spawned = spawned, nil

    reached = lambda do |name|
      seen = Set.new
      queue = [name]
      until queue.empty?
        task = Rake::Task[queue.shift]
        queue.concat(task.prerequisite_tasks.map(&:name)) if seen.add?(task.name)
      end
      seen
    end
    crates = -> (name) { reached.(name).grep(/\Acrates:/).map { |task| task.delete_prefix("crates:") }.sort }
    cargo = FERRO_GEMS.to_h do |gem|
      names = %w[compile test:rust rust:clippy rust:fmt rust:on_stack].map { |task| "#{task}:#{gem.short_name}" }
      [gem.short_name, [gem.with_needed.map(&:short_name), names.to_h { |name| [name, crates.(name)] }]]
    end
    whole = %w[package:fetch package:install test:tooling:beside test:tooling:macos rust:fmt:fix rust:clippy:fix]
    Rake::Task["rb_sys:env:default"].invoke
    tasks = ObjectSpace.each_object(FerroExtensionTask).to_a
    print "\n", JSON.generate(
      "spawned" => loading,
      "crates" => cargo,
      "whole" => whole.to_h { |name| [name, crates.(name)] },
      "env" => [ENV.fetch("RB_SYS_CARGO_MANIFEST_DIR", "unset"), ENV.fetch("RB_SYS_CARGO_PROFILE", "unset")],
      "patterns" => tasks.to_h { |task| [task.instance_variable_get(:@ferro_gem).name, task.source_patterns] },
      "files" => tasks.to_h { |task| [task.instance_variable_get(:@ferro_gem).dir, FileList[*task.source_patterns].to_a] },
    )
  RUBY

  def self.answers
    @answers ||= begin
      env = { "RB_SYS_CARGO_MANIFEST_DIR" => nil, "RB_SYS_CARGO_PROFILE" => nil }
      output, errors, status = Open3.capture3(env, RbConfig.ruby, "-e", CHILD, chdir: ROOT)
      raise "the child rake failed: #{errors}" unless status.success?

      JSON.parse(output.rpartition("\n").last)
    end
  end

  private def answers
    self.class.answers
  end

  # A rake that needs no crate, such as the one that lists the tasks or runs
  # RuboCop, would otherwise pay for cargo metadata and git on each gem.
  def test_loading_the_tasks_starts_no_process
    assert_empty answers.fetch("spawned")
  end

  # A gem copies crates from the gems it needs, so theirs are needed too.
  def test_each_task_that_runs_cargo_on_a_gem_or_reads_its_rust_needs_that_gem_s_crates_first
    answers.fetch("crates").each_value do |needed, tasks|
      tasks.each { |task, crates| assert_empty needed - crates, task }
    end
  end

  def test_each_task_that_runs_cargo_on_every_gem_needs_every_gem_s_crates
    gems = answers.fetch("crates").keys.sort

    answers.fetch("whole").each { |task, crates| assert_equal gems, crates, task }
  end

  def test_the_shared_env_task_leaves_each_makefile_its_own_crate
    manifest_dir, profile = answers.fetch("env")

    assert_equal "unset", manifest_dir
    assert_equal "release", profile
  end

  # rb_sys's source_files globs **/Cargo.{toml,lock} and **/.cargo/**/*
  # from the working directory, the repository's root, once per gem as
  # Rake loads the Rakefile. That walks the whole checkout, the shared
  # target/ and the bundle included: on Windows each walk took seconds, a
  # load took up to a minute, and the test watchdog stopped tests that
  # load it.
  def test_each_extension_task_looks_for_its_sources_in_its_own_gem
    patterns = answers.fetch("patterns")

    refute_empty patterns
    patterns.each do |name, globs|
      assert globs.all? { |glob| glob.start_with?("gems/#{name.delete_prefix('ferro-')}/") }, "#{name}: #{globs.inspect}"
    end
  end

  # A source file the patterns miss would leave a stale extension: every
  # tracked file that goes into a gem's compiled extension is among the
  # files of its task, and no file of another gem is.
  def test_each_extension_task_depends_on_every_file_that_goes_into_its_extension
    found = answers.fetch("files")
    listing, = Open3.capture2("git", "ls-files", "gems", chdir: ROOT)
    tracked = listing.lines.map(&:chomp)

    refute_empty found
    found.each do |dir, files|
      compiled = tracked.select do |file|
        (file.start_with?("#{dir}/ext/") && file.match?(/\.(rs|rb|c|h|toml|txt)\z/)) ||
          (file.start_with?("#{dir}/vendor/") && file.match?(%r{\.rs\z|/Cargo\.(toml|lock)\z})) ||
          file.match?(%r{\A#{Regexp.escape(dir)}/Cargo\.(toml|lock)\z})
      end

      refute_empty compiled, dir
      assert_empty compiled - files, dir
      assert(files.all? { |file| file.start_with?("#{dir}/") }, dir)
    end
  end
end
