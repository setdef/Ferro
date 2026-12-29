# frozen_string_literal: true

require_relative "impact"

# The checks CI's one macOS job runs for what a run's Impact reaches: those
# whose result can differ on macOS from Linux and Windows, where the gate
# runs every check (docs/contributors/design/gate.md, "The macOS job").
# macOS's runners are the scarcest of an organization's, so a run holds at
# most one of them, and a run that reaches none of these checks holds none.
#
# A gem that macOS doesn't build (FerroGem#built_on?) takes none of them
# there: nothing of it compiles, and its tests and package take the paths
# they take on Windows (gate.md, "The macOS job").
#
# A check reads macOS only where code takes a path there that it takes on
# no other system: code under a macOS cfg in a crate or in a gem's Rust, a
# macOS branch of a build script, a gem's Ruby or tests that branch on the
# platform, or the system's linker and loader, which every extension meets.
# RuboCop, Steep, RBS validation, RDoc, the document checks, REUSE, and the
# pin check read only files git tracks, so they never run here.
class MacosChecks
  # The platform's name, as an extension and FerroGem#option_sets_on name it.
  PLATFORM = "macos"

  # A gem's checks whose result can differ by system: its strict compile,
  # which compiles the code under a macOS cfg; its tests, the desktop tests
  # among them; RBS parity, which loads the extension and reads the
  # platform's signatures; Clippy, which lints the code under a macOS cfg;
  # and the packaging check, which builds the gem and loads it outside the
  # repository.
  SYSTEM = %w[compile:strict:%s test:%s rbs:parity:%s rust:%s package:check:%s].freeze

  # The gems whose code reaches macOS only through the linker and loader.
  # Cargo resolves the same crates for each on macOS as on Linux, and no
  # code the gem reaches in them has a macOS cfg. The one macOS cfg among
  # them is usage-argv's Platform::current (7.6.0, src/install.rs), which
  # neither usage-lib nor ferro-usage_lib calls. The gems' Rust, build
  # scripts, Ruby, and tests have no macOS branch, and their extensions
  # link copies of every crate, so no build script of theirs gives a
  # library a macOS name or search path, or binds an extension's names as
  # Ruby loads it. On macOS each takes only the packaging check, which
  # shows that it builds and loads there.
  # TestMacosChecks fails when one of them has a macOS branch in its
  # files; a crate that comes to have a macOS cfg is a reviewer's to find.
  LINKED_ONLY = %w[usage_lib].freeze

  # The checks a gem of LINKED_ONLY takes on macOS.
  LINKING = %w[package:check:%s].freeze

  # The tooling's tests that reach a macOS path no other system's run
  # shows, each with the files it reads, so that the job runs it when one
  # of them changed. The others pass the system in, as CONTRIBUTING.md
  # asks, and show a macOS branch on Linux.
  TOOLING = {
    # MemoryLimit::MECHANISM is the one for the system Ruby runs on, and
    # on macOS that one asks ps for the address space.
    "test/tasks/test_memory_limit.rb" => %w[tasks/memory_limit.rb test/test_helper.rb test/tasks/test_memory_limit.rb],
  }.freeze

  # The files that start TOOLING's tests: the task, the command and launcher
  # of TestCommand.in_memory, and the watchdog each test process loads. A
  # change to one can break the run whatever the tests read.
  STARTERS = %w[
    tasks/ci.rake
    tasks/test_command.rb
    tasks/memory_tmpdir.rb
    tasks/test_watchdog.rb
    tasks/test_watchdog_guard.rb
    tasks/late_tests.rb
    tasks/termination.rb
  ].freeze

  # [impact] What the run changed, an Impact on +gems+.
  # [gems] Every gem, in the gate's order; each has a +short_name+ and
  #   answers +built_on?+ and +option_sets_on+.
  def initialize(impact, gems:)
    @impact = impact
    @gems = gems
  end

  # The gate's tasks the job runs, in the gate's order: each of SYSTEM's
  # (LINKING's for a gem of LINKED_ONLY, none for a gem macOS doesn't
  # build) that the Impact runs for a gem.
  def tasks
    allowed = @gems.flat_map { |gem| templates(gem).map { |name| format(name, gem.short_name) } }.to_set
    @impact.tasks_for(@gems, repository: false).select { |name| allowed.include?(name) }
  end

  # Each gem and option set the job checks, as pairs: the sets whose
  # features change the code on macOS, of each gem whose sets the Impact
  # reaches and whose code takes a macOS path.
  def option_sets
    @impact.option_set_gems.reject { |gem| LINKED_ONLY.include?(gem.short_name) }
      .flat_map { |gem| gem.option_sets_on(PLATFORM).map { |set| [gem, set] } }
  end

  # Whether the job runs the tooling's tests of TOOLING: when the Impact
  # runs every check, or when a file that one of them reads, or that starts
  # them, changed.
  def tooling?
    @impact.full? || [*STARTERS, *TOOLING.values.flatten].intersect?(@impact.paths)
  end

  # Whether the run calls for any of it, and so for a macOS runner.
  def any?
    tooling? || !tasks.empty? || !option_sets.empty?
  end

  private def templates(gem)
    return [] unless gem.built_on?(PLATFORM)

    LINKED_ONLY.include?(gem.short_name) ? LINKING : SYSTEM
  end
end
