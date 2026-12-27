# frozen_string_literal: true

require "minitest/test_task"
require "open3"
require_relative "gate_part"
require_relative "macos_checks"
require_relative "option_set_check"
require_relative "test_command"
require_relative "test_shard"

# The gate for one gem, while you work on it: each task Impact::CHECKS
# names once for each gem, which is each check the pre-push gate runs for
# a gem, the one-gem form of each check that reads the whole repository
# and has one (TestGateAffected holds the list to both), and RuboCop on
# the gem's folder. The tooling's tests, REUSE, and the pins every gem
# must share have no task for one gem, so the full gate (rake with no
# arguments) alone runs them.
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

# The pre-push hook's gate (docs/contributors/design/gate.md, "What a push can affect"): the checks a push can affect, chosen
# by Impact from the files it changes since BASE, the commit it replaces on
# the remote, or the whole gate when Impact cannot rule anything out, less
# the slow tests, which CI runs ("The slow tests"). The
# checks that read only what git tracks run in a rake of their own,
# lint:static, beside the others, as the tooling's tests do
# (docs/contributors/design/gate.md, "Checks that run beside the others").
namespace :gate do
  desc "Run the gate's checks for what changed since BASE, or every check, all but the slow tests"
  task :affected, [:base] => %w[test:allow_desktop test:fast_tier] do |_, args|
    impact = Impact.between(args[:base], gems: FERRO_GEMS)
    puts "gate:affected: #{impact.description}"
    compiles, others = impact.other_tasks.partition { |name| name.start_with?("compile:strict") }
    beside_the_tooling_tests do
      Rake::Task["lint:static:beside"].invoke(args[:base])
      begin
        beside_the_option_sets(impact.changed_gems) do
          compiles.each { |name| Rake::Task[name].invoke(args[:base]) }
          # A gem's strict compile compiled the gems it needs too.
          impact.compiled_gems.flat_map(&:with_needed).uniq.each { |gem| Rake::Task["compile:assume:#{gem.short_name}"].invoke }
          beside_the_core_tests(impact.tested_gems) { others.each { |name| Rake::Task[name].invoke(args[:base]) } }
        end
      ensure
        Rake::Task["lint:static:wait"].invoke
      end
    end
  end
end

# The gate as CI's gate jobs run it (docs/contributors/design/gate.md,
# "What a trunk run checks"): the checks for what changed since each gem's
# base, BASES as Impact.bases_argument writes them, or the whole gate,
# rake's default task, when no gem has one. They run one after another, as
# the default task runs them, since a CI runner has the gate alone to run.
# A job that takes a part of the gate (PART, INDEX/COUNT) runs the checks
# of its share of the gems, and the repository's own checks if it has the
# first share ("Parts of the gate"; GatePart). Each part runs the shard of
# the tooling's tests with its index and count (Impact::SHARDED, TestShard).
namespace :gate do
  desc "Run the gate's checks for what changed since each gem's base (BASES), or every check, " \
    "or the part of them PART (INDEX/COUNT) names"
  task :since, [:bases, :part] => "test:allow_desktop" do |_, args|
    impact = Impact.for(args[:bases], gems: FERRO_GEMS)
    puts "gate:since: #{impact.description}"
    tasks = if args[:part].to_s.empty?
      impact.tasks
    else
      part = GatePart.new(args[:part], gems: FERRO_GEMS)
      names = [*("the repository" if part.repository?), *part.gems.map(&:short_name)]
      puts "gate:since: part #{args[:part]}: #{names.join(' ')}"
      impact.tasks_for(part.gems, repository: part.repository?)
    end
    tasks.each do |name|
      shard = (Impact::SHARDED.include?(name) && !args[:part].to_s.empty?) ? { TestShard::VARIABLE => args[:part] } : {}
      with_env(shard) { Rake::Task[name].invoke(args[:bases]) }
    end
  end
end

# Runs the block with +env+'s variables set, and puts back what each was
# before, a failed block too.
def with_env(env)
  before = env.keys.to_h { |name| [name, ENV.fetch(name, nil)] }
  ENV.update(env)
  yield
ensure
  ENV.update(before)
end

# CI's options jobs on each system (docs/contributors/design/gate.md,
# "Option sets in CI"): the option sets that change the code on this system,
# of each gem whose sets what changed since each gem's base can affect
# (Impact#option_set_gems), or the part of them a job takes
# (OptionSetCheck.part), and no other check, through the OptionSetCheck
# the hook uses for the gems a push changes. They use the desktop, so the
# task allows it.
namespace :gate do
  desc "Run the option sets for this system of the gems what changed since each gem's base (BASES) can affect, " \
    "or the part of them PART (INDEX/COUNT) names"
  task :option_sets, [:bases, :part] => "test:allow_desktop" do |_, args|
    abort "❌ no option set changes the code on #{RbConfig::CONFIG['host_os']}" if FERRO_GEMS.all? { |gem| gem.option_sets_on.empty? }

    impact = Impact.for(args[:bases], gems: FERRO_GEMS)
    sets = impact.option_set_gems.flat_map { |gem| gem.option_sets_on.map { |set| [gem, set] } }
    checks = OptionSetCheck.part(sets, args[:part]).map { |gem, set| OptionSetCheck.new(gem, set) }
    if checks.empty?
      puts "gate:option_sets: no option set of this system to check, for #{impact.description}"
      next
    end

    head, status = Open3.capture2("git", "rev-parse", "HEAD")
    abort "❌ git rev-parse HEAD failed" unless status.success?
    puts "gate:option_sets: #{checks.map(&:label).join(' ')}"
    OptionSetCheck.run_all(checks, head.strip)
  rescue Beside::Failure => e
    abort "❌ #{e.message}"
  end
end

# The tooling's tests whose result can differ on macOS, which gate:macos
# runs (MacosChecks::TOOLING), started as the whole suite is
# (tasks/test.rake). They are no check of the gate's, so they are defined
# here, with the job that runs them, and a change to MacosChecks reaches
# no gem's tests.
namespace :test do
  macos_tooling_tests = Minitest::TestTask.create("tooling:macos") do |t|
    t.test_prelude = %(require "tasks/test_watchdog")
    t.libs = %w[test .]
    t.test_globs = MacosChecks::TOOLING.keys
    t.warning = true
  end
  Rake::Task["test:tooling:macos"].clear_actions.clear_comments
  task "tooling:macos" => "crates" do
    sh(*TestCommand.in_memory(macos_tooling_tests, ruby: FileUtils::RUBY), verbose: macos_tooling_tests.verbose)
  end
end

# CI's one macOS job (docs/contributors/design/gate.md, "The macOS job"):
# the checks whose result can differ on macOS, for what changed since each
# gem's base (BASES), or for every gem, one after another as gate:since
# runs them, then the option sets that change the code on macOS, through
# the OptionSetCheck the hook uses (MacosChecks). They use the desktop, so
# the task allows it.
namespace :gate do
  desc "Run the checks only macOS can show, for what changed since each gem's base (BASES), or every gem"
  task :macos, [:bases] => "test:allow_desktop" do |_, args|
    abort "❌ gate:macos checks what only macOS shows, and this is #{RbConfig::CONFIG['host_os']}" unless FerroGem.host_platform == MacosChecks::PLATFORM

    impact = Impact.for(args[:bases], gems: FERRO_GEMS)
    checks = MacosChecks.new(impact, gems: FERRO_GEMS)
    puts "gate:macos: #{impact.description}"
    checks.tasks.each { |name| Rake::Task[name].invoke(args[:bases]) }
    Rake::Task["test:tooling:macos"].invoke if checks.tooling?
    sets = checks.option_sets.map { |gem, set| OptionSetCheck.new(gem, set) }
    next if sets.empty?

    head, status = Open3.capture2("git", "rev-parse", "HEAD")
    abort "❌ git rev-parse HEAD failed" unless status.success?
    puts "gate:macos: #{sets.map(&:label).join(' ')}"
    OptionSetCheck.run_all(sets, head.strip)
  rescue Beside::Failure => e
    abort "❌ #{e.message}"
  end
end

# The gate's checks that read only what git tracks (Impact::STATIC), which
# gate:affected runs in a rake of its own, beside the others. They use no
# desktop, so these tasks are not the gate's and do not allow it.
namespace :lint do
  desc "Run the gate's checks that read only what git tracks, for what changed since BASE, or every one"
  task :static, [:base] do |_, args|
    Impact.between(args[:base], gems: FERRO_GEMS).static_tasks.each { |name| Rake::Task[name].invoke(args[:base]) }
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

namespace :test do
  desc "Run the tests rake test runs, for what changed since BASE, or every one, all but the slow ones"
  task :affected, [:base] => "test:fast_tier" do |_, args|
    impact = Impact.between(args[:base], gems: FERRO_GEMS)
    puts "test:affected: #{impact.description}"
    beside_the_tooling_tests do
      beside_the_core_tests(impact.tested_gems) { impact.test_tasks.each { |name| Rake::Task[name].invoke } }
    end
  end
end

# Runs the block with the checks of each option set of +gems+ that changes
# the code on this platform in a rake beside it, then each set's desktop
# tests, after the block's, and waits for them all, a failed block too
# (OptionSetCheck). A set's checks take longer than the gate's for its gem,
# so they start first.
def beside_the_option_sets(gems)
  names = gems.flat_map { |gem| gem.option_sets_on.map { |set| "options:#{gem.short_name}:#{set}" } }
  return yield if names.empty?

  begin
    names.each { |name| Rake::Task["#{name}:beside"].invoke }
    yield
    names.each { |name| Rake::Task["#{name}:desktop"].invoke }
  ensure
    Rake::Task["options:wait"].invoke
  end
end

# Runs the block with the tests of +gems+ that leave the desktop alone in a
# rake for each gem, beside it, each started once its gem is compiled, and
# waits for them, a failed block too. Each gem's tests run apart from the
# others', so a gem's tests need not wait for every gem before it.
def beside_the_core_tests(gems)
  gems.each { |gem| Rake::Task["test:core:#{gem.short_name}:beside"].invoke }
  yield
ensure
  Rake::Task["test:core:wait"].invoke
end

# Runs the block with the tooling's tests in separate rakes beside it,
# and waits for them, a failed block too, so nothing still runs in a
# checkout the next push would move. Every push runs the tooling's tests,
# which read the tooling, not what the gems build, so they need not wait
# for the compiles and the gems' tests.
def beside_the_tooling_tests
  Rake::Task["test:tooling:beside"].invoke
  yield
ensure
  Rake::Task["test:tooling:wait"].invoke
end
