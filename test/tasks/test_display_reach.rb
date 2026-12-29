# frozen_string_literal: true

require "test_helper"
require_relative "../../tasks/cargo_metadata"
require_relative "../../tasks/ferro_gems"

# Tests that each gem CI's Wayland pass leaves out has nothing that could
# reach a display server, so that its tests' result can't differ there
# (docs/contributors/design/gate.md, "The Wayland pass").
class TestDisplayReach < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)

  # The variables that tell a program where a display server, or the session
  # bus that notifications and portals are on, listens.
  VARIABLES = /\b(?:WAYLAND_DISPLAY|WAYLAND_SOCKET|DISPLAY|DBUS_SESSION_BUS_ADDRESS)\b/

  # The same names as a crate reads them. Other crates' sources have DISPLAY
  # as a word, such as the windows crates' modules of the Display API.
  QUOTED = /"#{VARIABLES}"/

  # The C libraries that read those variables themselves, as a crate's
  # +links+ names them.
  LIBRARIES = /\A(?:atk|dbus|gdk|gtk|wayland|x11|xcb)/i

  def test_a_gem_the_wayland_pass_leaves_out_reaches_no_display
    found = FERRO_GEMS.reject(&:display).to_h { |gem| [gem.short_name, reach(gem)] }.reject { |_, names| names.empty? }

    assert_empty found, "these can reach a display server: give the gem's FerroGem no display: false"
  end

  # The search finds each way a gem reaches one: by a crate that reads the
  # variables, and by a C library.
  def test_the_search_finds_the_gems_that_do_reach_one
    gems = FERRO_GEMS.to_h { |gem| [gem.short_name, gem] }

    %w[arboard global_hotkey notify_rust rfd tao].each { |name| refute_empty reach(gems.fetch(name)), name }
  end

  # What of +gem+ can reach a display server: its files that name one of
  # VARIABLES, and the crates it locks that read one or link LIBRARIES.
  private def reach(gem)
    files = Dir.glob("#{gem.dir}/{lib,ext,test}/**/*.{rb,rs}", base: ROOT).select { |path| names?(File.join(ROOT, path), VARIABLES) }
    crates = CargoMetadata.of(File.join(ROOT, gem.dir)).fetch("packages").select do |package|
      package["links"]&.match?(LIBRARIES) || reads_variables?(File.dirname(package.fetch("manifest_path")))
    end
    files + crates.map { |package| package.fetch("name") }
  end

  private def reads_variables?(folder)
    @reads ||= {}
    @reads.fetch(folder) do
      @reads[folder] = Dir.glob(File.join(folder, "src/**/*.rs")).any? { |path| names?(path, QUOTED) }
    end
  end

  private def names?(path, pattern)
    File.file?(path) && File.binread(path).match?(pattern)
  end
end
