# frozen_string_literal: true

require "minitest/test_task"
require_relative "beside"
require_relative "cargo_metadata"
require_relative "desktop"
require_relative "fixture_builds"
require_relative "gate_answers"
require_relative "library_builds"
require_relative "test_command"
require_relative "test_shard"

Rake::Task["test"].clear if Rake::Task.task_defined?("test")

# The slow tests are too slow for the pre-push hook, so its task sets
# FERRO_FAST_TIER=1 (test:fast_tier), and leave them to CI, which runs them
# with the rest (docs/contributors/design/gate.md, "The slow tests").
fast_tier = "FERRO_FAST_TIER"

desc "Run every test: those that leave the desktop alone, the slow ones unless #{fast_tier}=1, " \
  "then the desktop tests if #{Desktop::VARIABLE}=1"
task test: %w[test:core test:slow test:desktop]

namespace :test do
  # Every test process loads the watchdog, which ends a hanging test with
  # its name instead of letting the run sit silent (tasks/test_watchdog.rb).
  watchdog = %(require "tasks/test_watchdog")

  desc "Run every test that leaves the desktop alone: the tooling's, then each gem's Rust and Ruby tests"
  task core: ["test:tooling", *FERRO_GEMS.map { |gem| "test:core:#{gem.short_name}" }]

  # The tests in each gem's test/desktop/, which use the session's desktop:
  # the clipboard, notifications, dialogs, and hotkeys (tasks/desktop.rb;
  # docs/contributors/design/gate.md, "The desktop tests"). Each gem that has them adds its own task below.
  desc "Run each gem's desktop tests, in this session, if #{Desktop::VARIABLE}=1 (the gate sets it)"
  task :desktop

  # The tests in each gem's test/slow/, whose files take too long for the
  # pre-push hook's minute (docs/contributors/design/gate.md, "The slow
  # tests"). Each gem that has them adds its own task below.
  desc "Run each gem's slow tests, unless #{fast_tier}=1 (the pre-push hook sets it)"
  task :slow

  # CI runs these again under a second display server (Wayland, after the
  # gate's X11), so they have a task of their own.
  desc "Run every gem's Ruby tests, the desktop ones if #{Desktop::VARIABLE}=1"
  task ruby: FERRO_GEMS.map { |gem| "test:ruby:#{gem.short_name}" }

  # The gate runs the desktop tests (the Rakefile's default task, and
  # tasks/gate.rake), so it sets the variable first.
  task :allow_desktop do
    ENV[Desktop::VARIABLE] = "1"
  end

  # The pre-push hook's task (tasks/gate.rake) leaves the slow tests to CI,
  # so it sets the variable first, for the rakes it starts beside it too.
  task :fast_tier do
    ENV[fast_tier] = "1"
  end

  # The tooling's tests can run split among processes (tasks/test_shard.rb).
  tooling_tests = Minitest::TestTask.create(:tooling) do |t|
    t.test_prelude = %(#{watchdog}; require "tasks/test_shard"; TestShard.install)
    t.libs = %w[test .]
    t.test_globs = ["test/**/test_*.rb"]
    t.warning = true
  end
  # What rake saves before the tooling's tests start, for them to read.
  tooling_reads = %w[test:cargo_metadata test:gate_answers test:library_builds]
  task tooling: tooling_reads
  # The tooling's tests that ask about a gem's crates read what Cargo
  # answered before they started (tasks/cargo_metadata.rb). The packaging
  # check's tests resolve fixture crates with cargo metadata --offline, which
  # needs every platform's dependencies in Cargo's cache; compiling downloads
  # only this machine's.
  task cargo_metadata: "package:fetch" do
    CargoMetadata.save(FERRO_GEMS.map(&:dir), File.expand_path("../tmp/cargo-metadata", __dir__))
  end
  # What each gem's build gives the crates below the libraries it uses, which
  # takes a cargo tree of every build (tasks/library_builds.rb). The trees are
  # of every system, so this needs every crate fetched too.
  task library_builds: "package:fetch" do
    LibraryBuilds.save(FERRO_GEMS, File.expand_path("../tmp/library-builds.json", __dir__))
  end
  # What tooling tests read of the Rakefile, which takes too long to
  # answer within a test's limit (tasks/gate_answers.rb).
  task :gate_answers do
    root = File.expand_path("..", __dir__)
    GateAnswers.save(root, File.join(root, "tmp/gate-answers.json"))
  end
  # Started as an argument list, as each gem's tests are (tasks/test_command.rb).
  Rake::Task["test:tooling"].clear_actions
  task :tooling do
    sh(*TestCommand.in_memory(tooling_tests, ruby: FileUtils::RUBY), verbose: tooling_tests.verbose)
  end

  # The pre-push hook's run starts the tooling's tests in separate
  # processes, beside its other checks, each running a share of the
  # tests, and wait for them at the end (docs/contributors/design/gate.md,
  # "Checks that run beside the others"). Each runs the tests' own command,
  # not a rake, and this rake fetches the crates once for them all, and saves
  # what they read. Both
  # ways start the tests through the launcher that puts their temporary
  # folder in memory ("Tests under the hook's load").
  tooling = Beside.split(Rake::Task["test:tooling"], count: TestShard.beside, variable: TestShard::VARIABLE,
    log: "tmp/test-tooling.log", command: TestCommand.in_memory(tooling_tests, ruby: FileUtils::RUBY))
  task "tooling:beside" => tooling_reads do
    tooling.each(&:start)
  end
  task "tooling:wait" do
    Beside.wait_all!(tooling)
  rescue Beside::Failure => e
    abort "❌ #{e.message}"
  end

  FERRO_GEMS.each do |gem|
    desc "Run #{gem.name}'s Rust unit tests"
    task "rust:#{gem.short_name}" => "crates:#{gem.short_name}" do
      next puts("test:rust:#{gem.short_name}: nothing to test, since #{gem.name} builds only on #{gem.built_on.join(', ')}") unless gem.built_on?

      cargo!("test", "--locked", *gem.test_hooks_features, *gem.chosen_options, chdir: gem.dir)
    end

    desktop_tests = Dir[File.join(gem.dir, "test/desktop/**/test_*.rb")]
    slow_tests = Dir[File.join(gem.dir, "test/slow/**/test_*.rb")]
    kinds = { core: [Dir[File.join(gem.dir, "test/**/test_*.rb")] - desktop_tests - slow_tests, false] }
    kinds[:slow] = [slow_tests, false] unless slow_tests.empty?
    kinds[:desktop] = [desktop_tests, true] unless desktop_tests.empty?
    kinds.each do |kind, (files, desktop)|
      name = "ruby:#{kind}:#{gem.short_name}"
      test_task = Minitest::TestTask.create(name) do |t|
        # Every desktop test skips, naming the reason, where there is no
        # desktop session.
        t.test_prelude = desktop ? %(#{watchdog}; require "tasks/desktop"; Desktop.skip_each_test_without_a_session) : watchdog
        t.libs = [File.join(gem.dir, "lib"), File.join(gem.dir, "test"), "."]
        t.test_globs = files
        t.warning = true
      end
      # A test process gets FERRO_DESKTOP=1 only if it runs desktop tests,
      # whatever the shell exported, and those run only when it is 1 here.
      Rake::Task["test:#{name}"].clear_actions.clear_comments
      task name => "compile:#{gem.short_name}" do
        if desktop && !Desktop.allowed?
          puts "test:desktop:#{gem.short_name}: skipped, since its tests would use this session's desktop " \
            "(set #{Desktop::VARIABLE}=1 to run them; the gate does)"
          next
        end
        if kind == :slow && ENV[fast_tier] == "1"
          puts "test:slow:#{gem.short_name}: skipped, since its tests take longer than the pre-push hook has " \
            "(#{fast_tier}=1); CI runs them"
          next
        end
        sh Desktop.run_env(desktop).merge(FixtureBuilds.env), FileUtils::RUBY, *TestCommand.argv(test_task), verbose: test_task.verbose
      end
    end

    task "ruby:#{gem.short_name}" => kinds.keys.map { |kind| "test:ruby:#{kind}:#{gem.short_name}" }

    desc "Run #{gem.name}'s tests that leave the desktop alone, Rust then Ruby"
    task "core:#{gem.short_name}" => ["test:rust:#{gem.short_name}", "test:ruby:core:#{gem.short_name}"]

    if kinds.key?(:slow)
      desc "Run #{gem.name}'s slow tests, unless #{fast_tier}=1 (the pre-push hook sets it)"
      task "slow:#{gem.short_name}" => "test:ruby:slow:#{gem.short_name}"
      task slow: "test:slow:#{gem.short_name}"
    end

    if kinds.key?(:desktop)
      desc "Run #{gem.name}'s desktop tests, in this session, if #{Desktop::VARIABLE}=1 (the gate sets it)"
      task "desktop:#{gem.short_name}" => "test:ruby:desktop:#{gem.short_name}"
      task desktop: "test:desktop:#{gem.short_name}"
    end

    desc "Run #{gem.name}'s tests, Rust then Ruby#{", the desktop ones if #{Desktop::VARIABLE}=1" if kinds.key?(:desktop)}"
    task gem.short_name => ["test:core:#{gem.short_name}", *kinds.keys.drop(1).map { |kind| "test:#{kind}:#{gem.short_name}" }]
  end

  # The pre-push hook's run starts each gem's tests that leave the desktop
  # alone in a rake of its own, once the gem is compiled, and goes on with
  # the other checks, the desktop tests among them, meanwhile
  # (docs/contributors/design/gate.md, "Checks that run beside the others").
  # The child takes the extension as compiled, and so does this rake from
  # then on, so neither writes it while the other has it loaded. Both take
  # the extensions of the gems it needs as compiled too, since compiling the
  # gem compiled them, and two children that compiled one needed gem each
  # would run its extconf.rb and make in one build folder at once. The
  # rakes share slots, so that a run holds the memory of a few gems' tests
  # and their compiles, not of every gem's.
  slots = Beside.slots
  core = FERRO_GEMS.to_h do |gem|
    name = gem.short_name
    assumed = gem.with_needed.map { |each| "compile:assume:#{each.short_name}" }
    beside = Beside.new(Rake::Task["test:core:#{name}"], log: "tmp/test-core-#{name}.log",
      command: [Gem.ruby, "-S", "rake", *assumed, "test:core:#{name}"], slots:)
    task "core:#{name}:beside" => ["compile:#{name}", *assumed] do
      beside.start
    end
    [name, beside]
  end
  task "core:wait" do
    Beside.wait_all!(core.values)
  rescue Beside::Failure => e
    abort "❌ #{e.message}"
  end
end
