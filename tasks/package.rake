# frozen_string_literal: true

require_relative "package_check"

# Builds +gems+ and the gems they need, each once and in FERRO_GEMS'
# order, and loads each from its package, with the compiled extensions.
# Each gem's scripts see the gems it declares alone, so one run of many
# gems' checks what a run for each would.
def check_packages(gems)
  checked = FERRO_GEMS & gems.flat_map(&:with_needed)
  PackageCheck.new(root: Dir.pwd, gems: checked.map { |gem| PackageCheck::Target.of(gem) }).fast
rescue PackageCheck::Failure => e
  abort "❌ #{e.message}"
end

namespace :package do
  # The packaging check resolves each packaged crate offline, which needs
  # every platform's dependencies in Cargo's cache, not only this
  # machine's. Fetching them from the gem's own lockfile is a no-op once
  # they are there. A gem's core tests, which may ask Cargo, offline, what
  # another system builds, need them too.
  namespace :fetch do
    FERRO_GEMS.each do |gem|
      task gem.short_name => "crates:#{gem.short_name}" do
        cargo!("fetch", "--locked", chdir: gem.dir)
      end
    end
  end
  task fetch: FERRO_GEMS.map { |gem| "package:fetch:#{gem.short_name}" }

  desc "Build each gem and load it from its package, with the compiled extensions (fast)"
  task check: %i[compile fetch] do
    PackageCheck.new(root: Dir.pwd, gems: FERRO_GEMS.map { |gem| PackageCheck::Target.of(gem) }).fast
  rescue PackageCheck::Failure => e
    abort "❌ #{e.message}"
  end

  desc "Install each gem into an empty GEM_HOME, compiling from the packaged sources (slow, not in the gate)"
  task install: "crates" do
    PackageCheck.new(root: Dir.pwd, gems: FERRO_GEMS.map { |gem| PackageCheck::Target.of(gem) }).full
  rescue PackageCheck::Failure => e
    abort "❌ #{e.message}"
  end

  namespace :check do
    FERRO_GEMS.each do |gem|
      # The check builds the gems it needs too, each against its own lockfile.
      desc "Build #{gem.name} and load it from its package"
      task gem.short_name => ["compile:#{gem.short_name}", *gem.with_needed.map { |each| "package:fetch:#{each.short_name}" }] do
        check_packages([gem])
      end
    end
  end
end
