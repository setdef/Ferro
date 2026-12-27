# frozen_string_literal: true

require "open3"
require_relative "option_set_check"
require_relative "steep_output"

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
    packages, others = others.partition { |name| name.start_with?("package:check:") }
    beside_the_tooling_tests do
      Rake::Task["lint:static:beside"].invoke(args[:base])
      begin
        beside_the_option_sets(impact.changed_gems) do
          # compile:strict and compile:strict:<gem> stand for compile and
          # compile:<gem>.
          compile_strictly(*compiles.map { |name| name.sub(":strict", "") }) unless compiles.empty?
          # A gem's strict compile compiled the gems it needs too.
          impact.compiled_gems.flat_map(&:with_needed).uniq.each { |gem| Rake::Task["compile:assume:#{gem.short_name}"].invoke }
          beside_the_core_tests(impact.tested_gems) do
            others.each { |name| Rake::Task[name].invoke(args[:base]) }
            check_packages_together(packages)
          end
        end
      ensure
        Rake::Task["lint:static:wait"].invoke
      end
    end
  end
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
  desc "Run the gate's checks that read only what git tracks, for what changed since BASE, or every one"
  task :static, [:base] do |_, args|
    impact = Impact.between(args[:base], gems: FERRO_GEMS)
    # One Steep for each gem Steep checks, several at once, since each
    # spends its time loading signatures, in a process that reads nothing
    # another writes. Where Steep runs whole, its task for every gem
    # stands for these runs and the ban on +untyped+.
    gems = impact.steep_gems.map(&:short_name)
    runs = gems.map { |gem| SteepOutput.gem_run(gem, jobs: SteepOutput::JOBS) }
    SteepOutput.run_all!(runs, width: SteepOutput.at_once)
    names = impact.static_tasks.map { |name| (name == "steep") ? "steep:no_untyped" : name }
    (names - gems.map { |gem| "steep:#{gem}" }).each { |name| Rake::Task[name].invoke(args[:base]) }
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
