# frozen_string_literal: true

require "minitest/test_task"
require "open3"
require_relative "check_times"
require_relative "gate_part"
require_relative "macos_checks"
require_relative "option_set_check"
require_relative "test_command"
require_relative "test_shard"

# The tasks CI's jobs run and the pre-push hook doesn't, apart from the
# hook's own tasks in tasks/gate.rake (docs/contributors/design/gate.md,
# "What a trunk run checks").

# The gate as CI's gate jobs run it (docs/contributors/design/gate.md,
# "What a trunk run checks"): the checks for what changed since each gem's
# base, BASES as Impact.bases_argument writes them, or the whole gate,
# rake's default task, when no gem has one. They run one after another, as
# the default task runs them, since a CI runner has the gate alone to run,
# but for the compiles and the packaging checks (run_checks).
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
    run_checks(tasks) do |name|
      shard = (Impact::SHARDED.include?(name) && !args[:part].to_s.empty?) ? { TestShard::VARIABLE => args[:part] } : {}
      with_env(shard) { Rake::Task[name].invoke(args[:bases]) }
    end
  end
end

# Runs +tasks+, checks of the gate for some gems, in the gate's order: the
# gems' strict compiles together first (compile_together), then the block
# with the name of each other task, and their packaging checks together last
# (check_packages_together), and prints how long each took (CheckTimes). With a compile and a packaging check for each
# gem, a job's time would grow with the gems its gems need.
def run_checks(tasks)
  compiles, others = tasks.partition { |name| name.start_with?("compile:strict:") }
  packages, others = others.partition { |name| name.start_with?("package:check:") }
  CheckTimes.print do |times|
    times.of(together(compiles)) { compile_together(compiles) } if compiles.any?
    others.each { |name| times.of(name) { yield name } }
    times.of(together(packages)) { check_packages_together(packages) } if packages.any?
  end
end

# The name CheckTimes gives +tasks+, one check of several gems: the check's,
# and each gem's, as <tt>package:check: url idna</tt>.
def together(tasks)
  check = tasks.first[/\A.*(?=:)/]
  "#{check}: #{tasks.map { |name| name.delete_prefix("#{check}:") }.join(' ')}"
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
    run_checks(checks.tasks) { |name| Rake::Task[name].invoke(args[:bases]) }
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
