# frozen_string_literal: true

require "yaml"
require_relative "needs_check"
require_relative "pin_check"

namespace :pins do
  desc "Fail when two gems lock different magnus or rb-sys versions or require different rb_sys gems, or when one requires another wrongly"
  task :check do
    lockfiles = FERRO_GEMS.to_h { |gem| [gem.name, File.read(File.join(gem.dir, "Cargo.lock"))] }
    requirements = FERRO_GEMS.to_h do |gem|
      [gem.name, gem.spec.runtime_dependencies.find { |dependency| dependency.name == "rb_sys" }&.requirement&.to_s]
    end
    pins = PinCheck.new(lockfiles:, requirements:).check!
    puts "✅ Every gem links #{pins.map { |crate, pin| "#{crate} #{pin}" }.join(' and ')}"
    packages = YAML.safe_load_file(".config/cutter.yml").fetch("packages")
    NeedsCheck.new(FERRO_GEMS, packages.map { |package| package.fetch("prefix").delete_suffix("/") }).check!
    puts "✅ Every gem requires the others as their versions ask, and is published after them"
  rescue NeedsCheck::Failure, PinCheck::Failure => e
    abort "❌ #{e.message}"
  end
end
