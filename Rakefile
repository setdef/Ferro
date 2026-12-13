# frozen_string_literal: true

require_relative "tasks/ferro_gems"
require_relative "tasks/impact"
require_relative "vendor/patched_crates"

# Every gem compiles into one target directory during development, so a
# shared dependency such as magnus compiles once
# (docs/contributors/design/repository.md). rb_sys's generated Makefile
# honors RB_SYS_CARGO_TARGET_DIR; the cargo tasks read CARGO_TARGET_DIR.
# An installed gem builds on its own.
ENV["RB_SYS_CARGO_TARGET_DIR"] ||= File.expand_path("target", __dir__)
ENV["CARGO_TARGET_DIR"] ||= ENV.fetch("RB_SYS_CARGO_TARGET_DIR")

# rb_sys's extension task asks Cargo for each gem's metadata as Rake
# loads the tasks, and Cargo then reads the patched crates that each
# gem's Cargo.toml takes from its vendor folder, so they are written
# first (docs/contributors/design/repository.md, "A crate patched in
# vendor/"). A write whose stamp matches changes nothing.
patched_crates = PatchedCrates.new(root: __dir__)
FERRO_GEMS.each do |gem|
  patched_crates.write(File.join(__dir__, gem.dir)).each { |folder| warn "Wrote #{folder}" }
end

# A gem whose extension links another gem's shared library, such as
# ferro-runtime's, holds a copy of that gem's crates, which its Cargo.toml
# takes (FerroGem#shared), so they are copied once the patched crates are
# written (gems/runtime/docs/contributors/design.md, "A gem that links the
# library"). A folder that matches is left as it is.
FERRO_GEMS.each do |gem|
  gem.takes.each do |name, folders|
    owner = FERRO_GEMS.find { |each| each.name == name }
    FerroRuntimeBuild.copy(File.join(__dir__, owner.dir), folders, File.join(__dir__, gem.dir))
  end
end

Dir.glob("tasks/*.rake").each { |file| import file }

# The gate runs the desktop tests too, in the session that runs it, so its
# first step sets FERRO_DESKTOP=1. Its checks are Impact::CHECKS, which also
# says how each is cut to the gems a push changes (rake gate:affected).
# docs/contributors/design/gate.md explains both.
desc "The gate: every check, across every gem, the desktop tests included"
task default: ["test:allow_desktop", *Impact::CHECKS.keys]
