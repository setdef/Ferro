# frozen_string_literal: true

require "open3"
require_relative "hook_checks"
require_relative "option_set_check"
require_relative "steep_output"

# The gate for one gem, while you work on it: each task Impact::CHECKS
# names once for each gem, which is each check the pre-push gate runs for
# a gem, the one-gem form of each check that reads the whole repository
# and has one, and RuboCop on the gem's folder. The repository's tests, REUSE,
# and the pins every gem must share have no task for one gem, so the full
# gate (rake with no arguments) alone runs them.
namespace :gate do
  FERRO_GEMS.each do |gem|
    desc "Run every check of the gate for #{gem.name} alone, its desktop tests included"
    task gem.short_name => [
      "test:allow_desktop",
      "compile:strict:#{gem.short_name}",
      "test:#{gem.short_name}",
      "steep:#{gem.short_name}",
      "steep:no_untyped:#{gem.short_name}",
      "rbs:validate:#{gem.short_name}",
      "rbs:parity:#{gem.short_name}",
      "docs:placement:#{gem.short_name}",
      "docs:visibility:#{gem.short_name}",
      "docs:pages:#{gem.short_name}",
      "rdoc:check:#{gem.short_name}",
      "rust:#{gem.short_name}",
      "package:check:#{gem.short_name}",
    ] do
      sh "bundle", "exec", "rubocop", gem.dir
    end
  end
end

# The pre-push hook's gate (docs/contributors/design/gate.md, "What the
# hook leaves to CI"): the checks nearest what a push changes since BASE,
# the commit it replaces on the remote, which HookChecks chooses, less the
# slow tests ("The slow tests"). CI runs every check the push can affect
# after it. The checks that read only what git tracks run in a rake of
# their own, lint:static, beside the others ("Checks that run beside the
# others").
namespace :gate do
  desc "Run the pre-push hook's checks for what changed since BASE, the repository's alone without one"
  task :affected, [:base] => %w[test:allow_desktop test:fast_tier] do |_, args|
    checks = HookChecks.new(Impact.between(args[:base], gems: FERRO_GEMS))
    puts "gate:affected: #{checks.description}"
    compiles, others = checks.other_tasks.partition { |name| name.start_with?("compile:strict") }
    packages, others = others.partition { |name| name.start_with?("package:check:") }
    Rake::Task["lint:static:beside"].invoke(args[:base])
    early = checks.gems.map { |gem| checks_without_the_extension(gem) }
    begin
      beside_the_option_sets(checks.option_sets) do
        compile_together(compiles) { early.each(&:start) }
        beside_the_core_tests(checks.gems) do
          others.each { |name| Rake::Task[name].invoke(args[:base]) }
          check_packages_together(packages)
        end
      end
    ensure
      begin
        Beside.wait_all!(early)
      rescue Beside::Failure => e
        abort "❌ #{e.message}"
      ensure
        Rake::Task["lint:static:wait"].invoke
      end
    end
  end
end

# Runs +tasks+, each compile:strict:<gem>, as one compile of their gems and the
# gems those need, with the block that compile_strictly takes.
def compile_together(tasks, &)
  return if tasks.empty?

  compile_strictly(FERRO_GEMS.select { |gem| tasks.include?("compile:strict:#{gem.short_name}") }, &)
end

# Runs +tasks+, each package:check:<gem>, as one packaging check of their
# gems, since each gem's own builds and checks every gem it needs again.
def check_packages_together(tasks)
  return if tasks.empty?

  tasks.each { |name| Rake::Task[name].prerequisite_tasks.each(&:invoke) }
  check_packages(FERRO_GEMS.select { |gem| tasks.include?("package:check:#{gem.short_name}") })
end

# The gate's checks that read only what git tracks (Impact::STATIC), which
# gate:affected runs in a rake of its own, beside the others. They use no
# desktop, so these tasks are not the gate's and do not allow it.
namespace :lint do
  desc "Run the pre-push hook's checks that read only what git tracks, for what changed since BASE"
  task :static, [:base] do |_, args|
    checks = HookChecks.new(Impact.between(args[:base], gems: FERRO_GEMS))
    # A Steep for each gem the hook checks (at most one), in a process that
    # reads nothing another writes.
    gems = checks.gems.map(&:short_name)
    runs = gems.map { |gem| SteepOutput.gem_run(gem, jobs: SteepOutput::JOBS) }
    SteepOutput.run_all!(runs, width: SteepOutput.at_once)
    (checks.static_tasks - gems.map { |gem| "steep:#{gem}" }).each { |name| Rake::Task[name].invoke(args[:base]) }
  end

  static = nil
  namespace :static do
    task :beside, [:base] do |_, args|
      static = Beside.new(Rake::Task["lint:static"], log: "tmp/lint-static.log",
        command: [Gem.ruby, "-S", "rake", "lint:static[#{args[:base]}]"]).start
    end

    task :wait do
      static&.wait!
    rescue Beside::Failure => e
      abort "❌ #{e.message}"
    end
  end
end

# The checks of each gem's option sets, which gate:affected runs beside its
# own for the gems a push changes (OptionSetCheck): options:<gem>:<set>:beside
# moves the set's checkout to the commit checked and starts its checks
# that leave the desktop alone, and options:<gem>:<set>:desktop waits for
# them and runs its desktop tests. They use the desktop, so only the gate,
# which allows it, runs them.
namespace :options do
  checks = FERRO_GEMS.flat_map { |gem| gem.option_sets.keys.map { |set| OptionSetCheck.new(gem, set) } }
  checks.each do |check|
    task "#{check.label}:beside" do
      head, status = Open3.capture2("git", "rev-parse", "HEAD")
      abort "❌ git rev-parse HEAD failed" unless status.success?
      check.start(head.strip)
    rescue Beside::Failure => e
      abort "❌ #{e.message}"
    end

    task "#{check.label}:desktop" do
      check.finish
    rescue Beside::Failure => e
      abort "❌ #{e.message}"
    end
  end

  task :wait do
    Beside.wait_all!(checks)
  rescue Beside::Failure => e
    abort "❌ #{e.message}"
  end
end

# Runs the block with the checks of each option set of +labels+, as
# FERRO_OPTIONS names them, in a rake beside it, then each set's desktop
# tests, after the block's, and waits for them all, a failed block too
# (OptionSetCheck). A set's checks take longer than the gate's for its gem,
# so they start first.
def beside_the_option_sets(labels)
  names = labels.map { |label| "options:#{label}" }
  return yield if names.empty?

  begin
    names.each { |name| Rake::Task["#{name}:beside"].invoke }
    yield
    names.each { |name| Rake::Task["#{name}:desktop"].invoke }
  ensure
    Rake::Task["options:wait"].invoke
  end
end

# The checks of +gem+ that read no compiled extension, in a rake to start beside
# the compile: its Rust tests, Clippy, the other Rust checks, and rbs validate.
# Cargo builds the tests and what Clippy reads in the target folder's +debug+,
# apart from the compile's +release+. This rake then has nothing left to do for
# them.
def checks_without_the_extension(gem)
  names = %w[test:rust:%s rust:clippy:%s rust:fmt:%s rust:on_stack:%s rbs:validate:%s].map { |name| format(name, gem.short_name) }
  names.each { |name| Rake::Task[name].clear }
  Beside.new(names.join(" "), log: "tmp/early-#{gem.short_name}.log", command: [Gem.ruby, "-S", "rake", *names])
end

# Runs the block with the Ruby tests of +gems+ that leave the desktop alone
# beside it, each gem's in a process of its own, started once its gem is
# compiled, and waits for them, a failed block too. Each gem's tests run apart
# from the others', so a gem's tests need not wait for every gem before it.
def beside_the_core_tests(gems)
  gems.each { |gem| Rake::Task["test:core:#{gem.short_name}:beside"].invoke }
  yield
ensure
  Rake::Task["test:core:wait"].invoke
end
