# frozen_string_literal: true

require_relative "cutter_packages"
require_relative "needs_check"
require_relative "pin_check"

namespace :pins do
  desc "Fail when two gems lock different magnus or rb-sys versions or require different rb_sys gems, when one requires another wrongly, " \
    "or when Cutter would publish one before a gem it requires"
  task :check do
    lockfiles = FERRO_GEMS.to_h { |gem| [gem.name, File.read(File.join(gem.dir, "Cargo.lock"))] }
    requirements = FERRO_GEMS.to_h do |gem|
      [gem.name, gem.spec.runtime_dependencies.find { |dependency| dependency.name == "rb_sys" }&.requirement&.to_s]
    end
    pins = PinCheck.new(lockfiles:, requirements:).check!
    puts "✅ Every gem links #{pins.map { |crate, pin| "#{crate} #{pin}" }.join(' and ')}"
    NeedsCheck.new(FERRO_GEMS).check!
    CutterPackages.new.check!
    puts "✅ Every gem requires the others as their versions ask, and is published after them"
  rescue CutterPackages::Failure, NeedsCheck::Failure, PinCheck::Failure => e
    abort "❌ #{e.message}"
  end
end

namespace :cutter do
  desc "Write the packages of Cutter's settings: every gem, after the gems it requires"
  task :packages do
    CutterPackages.new.write
  rescue CutterPackages::Failure => e
    abort "❌ #{e.message}"
  end
end
