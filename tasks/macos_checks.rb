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
# The checks that read only files git tracks and locked gems never run here
# (Impact::SAME_EVERYWHERE).
class MacosChecks
  # The platform's name, as an extension and FerroGem#option_sets_on name it.
  PLATFORM = "macos"

  # A gem's checks whose result can differ by system: its strict compile,
  # which compiles the code under a macOS cfg; its tests, the desktop tests
  # among them; RBS parity, which loads the extension and reads the
  # platform's signatures; Clippy, which lints the code under a macOS cfg;
  # and the packaging check, which builds the gem and loads it outside the
  # repository.
  SYSTEM = %w[compile:strict:%s test:%s rbs:parity:%s rust:clippy:%s package:check:%s].freeze

  # The checks that compare what RDoc lists with the gem as it loads, so
  # what macOS alone has shows only here: they run for the gems that
  # document something for macOS alone (FerroGem#documented_alone_on?).
  DOCUMENTS = %w[docs:visibility:%s docs:pages:%s].freeze

  # [impact] What the run changed, an Impact on +gems+.
  # [gems] Every gem, in the gate's order; each has a +short_name+ and
  #   answers +built_on?+, +documented_alone_on?+, and +option_sets_on+.
  def initialize(impact, gems:)
    @impact = impact
    @gems = gems
  end

  # The gate's tasks the job runs, in the gate's order: each of SYSTEM's
  # that the Impact runs for a gem macOS builds, and each of DOCUMENTS' for
  # such a gem that documents something for macOS alone.
  def tasks
    built = @gems.select { |gem| gem.built_on?(PLATFORM) }
    documented = built.select { |gem| gem.documented_alone_on?(PLATFORM) }
    allowed = (built.product(SYSTEM) + documented.product(DOCUMENTS)).to_set { |gem, name| format(name, gem.short_name) }
    @impact.tasks_for(@gems, repository: false, platform: PLATFORM).select { |name| allowed.include?(name) }
  end

  # Each gem and option set the job checks, as pairs: the sets whose
  # features change the code on macOS, of each gem whose sets the Impact
  # reaches.
  def option_sets
    @impact.option_set_gems.flat_map { |gem| gem.option_sets_on(PLATFORM).map { |set| [gem, set] } }
  end

  # Whether the run calls for any of it, and so for a macOS runner.
  def any?
    !tasks.empty? || !option_sets.empty?
  end
end
