# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

# Checks that every gem links the same magnus and rb-sys.
#
# Each gem is its own Cargo workspace with its own Cargo.lock, so nothing
# stops two gems from drifting to different versions of the binding
# crates. Then a fix in one magnus reaches only some gems, and the shared
# target directory compiles both. docs/contributors/design/repository.md
# makes agreement a gate: every gem's lockfile names the same version and
# source of each crate below, and every gemspec asks for the same rb_sys
# gem.
#
# A gem may vendor one of these crates, patched, at the version the others
# lock (docs/contributors/design/repository.md, "Builds"). Its lockfile
# names it as a path package, with no source, so a local pin agrees with
# any source of the same version. Every copy is the same patched crate, so
# the copies must also be identical, file for file: one gem's copy is the
# others' with nothing but the folder's name changed.
class PinCheck
  # The crates every gem links to talk to Ruby.
  CRATES = %w[magnus rb-sys].freeze

  # Raised when the gems disagree; the message names each pin.
  class Failure < StandardError; end

  # [lockfiles] Each gem's name and the text of its Cargo.lock.
  # [requirements] Each gem's name and its rb_sys gem requirement, or
  #   +nil+ for a gem with no native extension.
  # [vendored] Each gem's name and its vendored magnus, as a hash from a
  #   file's path within the copy to its bytes; +nil+ or absent for a gem
  #   that vendors none.
  def initialize(lockfiles:, requirements:, vendored: {})
    @lockfiles = lockfiles
    @requirements = requirements
    @vendored = vendored.compact
  end

  # Raises Failure unless the gems agree. Returns the agreed pins.
  def check!
    problems = CRATES.filter_map { |crate| disagreement(crate, @lockfiles.transform_values { |lock| pin(lock, crate) }) }
    requirements = @requirements.compact
    problems << describe("the rb_sys gem", requirements) if requirements.values.uniq.size > 1
    problems.concat(copy_differences)
    raise Failure, problems.join("\n") if problems.any?

    CRATES.to_h do |crate|
      [crate, @lockfiles.values.filter_map { |lock| pin(lock, crate) }.min_by { |pin| local?(pin) ? 1 : 0 }]
    end
  end

  # The <tt>version (source)</tt> a Cargo.lock locks +crate+ at, or +nil+.
  # A lockfile holding two versions of the crate yields both.
  def self.pin(lock, crate)
    lock.split(/^\[\[package\]\]$/).filter_map do |block|
      next unless block[/^name = "([^"]+)"$/, 1] == crate

      "#{block[/^version = "([^"]+)"$/, 1]} (#{block[/^source = "([^"]+)"$/, 1] || 'local'})"
    end.sort.join(", ").then { |pins| pins.empty? ? nil : pins }
  end

  # One line for each gem whose vendored copy differs from the first gem's,
  # naming the first file, by path, that is missing, extra, or different.
  private def copy_differences
    first, *others = @vendored.sort.to_h.to_a
    return [] unless first

    differing = others.filter_map do |gem, files|
      path = (first.last.keys | files.keys).sort.find { |file| first.last[file] != files[file] }
      "  #{gem} differs from #{first.first} in #{path}" if path
    end
    differing.empty? ? [] : ["Gems vendor different magnus copies:", *differing].then { |lines| [lines.join("\n")] }
  end

  private def pin(lock, crate)
    self.class.pin(lock, crate)
  end

  private def disagreement(crate, pins)
    found = pins.compact
    versions = found.values.map { |pin| pin.gsub(/ \([^)]*\)/, "") }
    sourced = found.values.reject { |pin| local?(pin) }
    describe(crate, found) if versions.uniq.size > 1 || sourced.uniq.size > 1
  end

  private def local?(pin)
    pin.include?("(local)")
  end

  private def describe(what, pins)
    "Gems disagree on #{what}:\n#{pins.sort.map { |gem, pin| "  #{gem}: #{pin}" }.join("\n")}"
  end
end
