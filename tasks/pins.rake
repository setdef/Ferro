# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

require "open3"
require_relative "pin_check"

# The files git tracks in a gem's vendored magnus, as a hash from each path
# within the copy to its bytes, or +nil+ for a gem that vendors none.
def vendored_magnus(gem)
  listing, status = Open3.capture2("git", "ls-files", "-z", "--", "vendor/magnus_*", chdir: gem.dir)
  raise "git ls-files failed in #{gem.dir}" unless status.success?

  listing.split("\0").to_h { |path| [path.split("/", 3).last, File.binread(File.join(gem.dir, path))] }.then { |files| files.empty? ? nil : files }
end

namespace :pins do
  desc "Fail when two gems lock different magnus or rb-sys versions, require different rb_sys gems, or vendor magnus copies that differ"
  task :check do
    lockfiles = FERRO_GEMS.to_h { |gem| [gem.name, File.read(File.join(gem.dir, "Cargo.lock"))] }
    requirements = FERRO_GEMS.to_h do |gem|
      [gem.name, gem.spec.runtime_dependencies.find { |dependency| dependency.name == "rb_sys" }&.requirement&.to_s]
    end
    vendored = FERRO_GEMS.to_h { |gem| [gem.name, vendored_magnus(gem)] }
    pins = PinCheck.new(lockfiles:, requirements:, vendored:).check!
    puts "✅ Every gem links #{pins.map { |crate, pin| "#{crate} #{pin}" }.join(' and ')}"
  rescue PinCheck::Failure => e
    abort "❌ #{e.message}"
  end
end
