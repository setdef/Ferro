# frozen_string_literal: true

require_relative "cargo_output"
require_relative "lint"
require_relative "ruby_objects_on_heap"

# Runs a cargo command, failing the task on any warning (CargoOutput).
def cargo!(*command, chdir:)
  CargoOutput.run!("cargo", *command, chdir:)
rescue CargoOutput::Failure => e
  abort "❌ #{e.message}"
end

# Each gem's crate is its own Cargo workspace
# (docs/contributors/design/repository.md), so every cargo task runs once
# per gem.
namespace :rust do
  FERRO_GEMS.each do |gem|
    namespace :clippy do
      # A gem with test hooks is linted as it installs, without them, and
      # as it builds here, with them (FerroGem#test_hooks); a gem with
      # option sets, once more with each that compiles more of its Rust, so
      # code a Cargo feature gates compiles without a warning too
      # (FerroGem#clippy_feature_sets).
      # Clippy compiles what it lints, so it lints a gem only on a platform
      # the gem's crate builds on (FerroGem#built_on?).
      desc "Run Clippy, warnings as errors, on #{gem.name}"
      task gem.short_name => "crates:#{gem.short_name}" do
        next puts("rust:clippy:#{gem.short_name}: nothing to lint, since #{gem.name} builds only on #{gem.built_on.join(', ')}") unless gem.built_on?

        gem.clippy_feature_sets.each do |features|
          cargo!("clippy", "--locked", "--all-targets", *features, "--", "-D", "warnings", chdir: gem.dir)
        end
      end
    end

    namespace :fmt do
      desc "Check #{gem.name}'s Rust formatting"
      task gem.short_name => "crates:#{gem.short_name}" do
        cargo!("fmt", "--all", "--check", chdir: gem.dir)
      end
    end

    namespace :on_stack do
      desc "Fail on a heap container in #{gem.name}'s Rust that names a magnus type holding a Ruby object"
      task gem.short_name => "crates:#{gem.short_name}" do
        found = RubyObjectsOnHeap.gem_violations(gem)
        abort <<~ERROR if found.any?
          ❌ A Ruby object may be in the heap in #{gem.name} (docs/contributors/design/gate.md, "Ruby objects on the heap"):
          #{found.map { |line| "  #{line}" }.join("\n")}

          Ruby's garbage collector reads the stack, not a Rust container, so it can free an object kept there.
          Keep each Ruby object in a local variable or an array on the stack until Ruby has it.
        ERROR

        puts "✅ #{gem.name} keeps no Ruby object in a heap container it names"
      end
    end

    desc "Run every Rust lint on #{gem.name}"
    task gem.short_name => %W[
      rust:clippy:#{gem.short_name}
      rust:fmt:#{gem.short_name}
      rust:on_stack:#{gem.short_name}
      rust:no_allows
    ]
  end

  desc "Fail on a Ruby object in a heap container in any gem"
  task on_stack: FERRO_GEMS.map { |gem| "rust:on_stack:#{gem.short_name}" }

  desc "Run Clippy on every gem"
  task clippy: FERRO_GEMS.map { |gem| "rust:clippy:#{gem.short_name}" }

  desc "Check every gem's Rust formatting"
  task fmt: FERRO_GEMS.map { |gem| "rust:fmt:#{gem.short_name}" }

  desc "Format every gem's Rust"
  task "fmt:fix" => "crates" do
    FERRO_GEMS.each { |gem| sh "cargo", "fmt", "--all", chdir: gem.dir }
  end

  desc "Apply Clippy's suggested fixes to every gem (rewrites files; review the diff)"
  task "clippy:fix" => "crates" do
    FERRO_GEMS.select(&:built_on?).each do |gem|
      sh "cargo", "clippy", "--fix", "--allow-dirty", "--allow-staged", "--locked", "--all-targets", chdir: gem.dir
    end
  end

  desc "Forbid #[allow(clippy::...)] except approved exceptions"
  task :no_allows do
    Lint.load(File.expand_path("../clippy_exceptions.rb", __dir__)).enforce!(
      glob: "gems/*/ext/**/*.rs",
      pattern: /#\[allow\(clippy::/,
      violation_name: "#[allow(clippy::...)]"
    )
  end
end

namespace :lint do
  desc "Run every Rust lint on every gem"
  task rust: %w[rust:clippy rust:fmt rust:on_stack rust:no_allows]
end
