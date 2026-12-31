# frozen_string_literal: true

require_relative "tasks/ferro_gems"
require_relative "tasks/impact"
require_relative "vendor/patched_crates"
require_relative "gems/rb_sys/ext/ferro_rb_sys/library_crate"

# Every gem compiles into one target directory during development, so a
# shared dependency such as magnus compiles once
# (docs/contributors/design/repository.md). rb_sys's generated Makefile
# honors RB_SYS_CARGO_TARGET_DIR; the cargo tasks read CARGO_TARGET_DIR.
# An installed gem builds on its own.
ENV["RB_SYS_CARGO_TARGET_DIR"] ||= File.expand_path("target", __dir__)
ENV["CARGO_TARGET_DIR"] ||= ENV.fetch("RB_SYS_CARGO_TARGET_DIR")

# A gem's Cargo.toml takes crates that git does not hold in the gem's
# folder: the patched crates of its vendor folder
# (docs/contributors/design/repository.md, "A crate patched in vendor/"),
# and the library crates of the gems whose shared libraries it uses, which
# its extconf.rb copies in as it builds. crates:<gem> writes both, and each
# task that runs Cargo on a gem, or reads its Rust, needs it first. It asks
# git for the patched crates' commits, so it does not run as Rake loads the
# tasks, and a rake that needs no crate starts no git for one. A write that
# finds its folder up to date changes nothing. A gem copies some of its
# crates from the folders of the gems it needs, patched crates among them,
# so theirs are written first.
patched_crates = PatchedCrates.new(root: __dir__)
namespace :crates do
  FERRO_GEMS.each do |gem|
    task gem.short_name => gem.needs.map { |need| "crates:#{need}" } do
      patched_crates.write(File.join(__dir__, gem.dir)).each { |folder| warn "Wrote #{folder}" }
      gem.needed_library_crates.each do |needed, source, folder|
        library_crate = FerroRbSysLibraryCrate.new(source: File.join(__dir__, needed.dir, source), folder:)
        warn "Wrote #{gem.dir}/#{folder}" if library_crate.write(File.join(__dir__, gem.dir))
      end
    end
  end
end

desc "Write the crates each gem's Cargo.toml takes that git does not hold, as cargo run by hand needs"
task crates: FERRO_GEMS.map { |gem| "crates:#{gem.short_name}" }

Dir.glob("tasks/*.rake").each { |file| import file }

# The pre-push hook's checks, for what you have changed since your work left
# trunk, committed or not (tasks/gate.rake;
# docs/contributors/design/gate.md, "The pre-push hook").
desc "The pre-push hook's checks, for what you have changed, committed or not"
task default: "gate:affected"

# The gate runs the desktop tests too, in the session that runs it, so its
# first step sets FERRO_DESKTOP=1. Its checks are Impact::CHECKS, which also
# says how each is cut to some of the gems. docs/contributors/design/gate.md
# explains both.
desc "Every check of every gem, the desktop tests included, which CI runs in parts"
task "gate:every_gem" => ["test:allow_desktop", *Impact::CHECKS.keys]
