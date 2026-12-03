# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

require "rubygems"

# A gem's version, as the tasks read it.
#
# Ferro writes versions as SemVer: <tt>0.1.0</tt>, or a prerelease such as
# <tt>1.0.0-beta.1</tt>, in version.rb, in tags, and in CHANGELOG headings
# (AGENTS.md, "Committing"). RubyGems stores that version as
# <tt>1.0.0.pre.beta.1</tt>, which is how Gemfile.lock and the built
# package's file name spell it. Versions released before that rule, such
# as <tt>0.1.0.pre.4</tt>, were written in RubyGems' form, and still are
# wherever they are tagged. This class reads either form, remembers which
# one it was given, and writes it back unchanged with #to_s; #rubygems and
# #cargo write the other two spellings. Ordering is RubyGems', which is
# what users' Bundler applies: it reads the hyphen of <tt>0.1.0-pre.5</tt>
# as <tt>.pre.</tt>, giving <tt>0.1.0.pre.pre.5</tt>, which sorts before
# <tt>0.1.0.pre.4</tt>, because a text segment sorts before a number.
#
# === Example
#
#   GemVersion.parse("1.0.0-beta.1").rubygems  # => "1.0.0.pre.beta.1"
#   GemVersion.parse("0.1.0.pre.2").cargo      # => "0.1.0-pre.2"
class GemVersion
  include Comparable

  # SemVer's hyphenated form: three release numbers and a prerelease that
  # starts with a label, with no leading zeros in a numeric identifier.
  SEMVER = /\A(?:0|[1-9][0-9]*)(?:\.(?:0|[1-9][0-9]*)){2}-[a-zA-Z][a-zA-Z0-9]*(?:\.(?:0|[1-9][0-9]*|[0-9]*[a-zA-Z][a-zA-Z0-9]*))*\z/

  # Parses +string+, such as <tt>"0.1.0"</tt>, <tt>"1.0.0-beta.1"</tt>, or
  # RubyGems' <tt>"0.1.0.pre.2"</tt>. Raises ArgumentError for anything
  # else. A hyphenated version must be SemVer: three release numbers, a
  # prerelease that starts with a label (RubyGems would read
  # <tt>1.0.0-1</tt> as a different version than it looks), and no leading
  # zeros. The result writes the string back exactly as given with #to_s.
  def self.parse(string)
    raise ArgumentError, "#{string.inspect} is not a version" unless Gem::Version.correct?(string)

    hyphenated = string.include?("-")
    raise ArgumentError, "#{string} is not SemVer. Write a prerelease like 1.0.0-beta.1." if hyphenated && !string.match?(SEMVER)

    if hyphenated
      base, label = string.split("-", 2)
      release = Gem::Version.new(base).segments
      prerelease = label.split(".").map { |identifier| identifier.match?(/\A\d+\z/) ? identifier.to_i : identifier }
    else
      segments = Gem::Version.new(string).segments
      release = segments.take_while { |segment| segment.is_a?(Integer) }
      prerelease = segments.drop(release.size)
    end
    raise ArgumentError, "#{string} has more than three release segments" if release.size > 3

    new((release + [0, 0, 0]).first(3), prerelease, semver: hyphenated || prerelease.empty?, text: (string unless hyphenated))
  end

  # [release] Three Integers: major, minor, patch.
  # [prerelease] The prerelease identifiers, such as <tt>["pre", 2]</tt>, or
  #   none.
  # [semver] Whether #to_s writes a prerelease with a hyphen (SemVer) rather
  #   than RubyGems' <tt>.pre.</tt> dots.
  # [text] The exact string a dotted version was parsed from, which #to_s
  #   returns unchanged, or nil.
  def initialize(release, prerelease = [], semver: true, text: nil)
    @text = text
    @release = release
    @prerelease = prerelease
    @semver = semver
  end

  # Whether this is a prerelease, such as <tt>0.1.0.pre.2</tt>.
  def prerelease?
    !@prerelease.empty?
  end

  # Orders versions as RubyGems does.
  def <=>(other)
    to_gem_version <=> other.to_gem_version if other.is_a?(GemVersion)
  end

  # The version as RubyGems reads it.
  def to_gem_version
    Gem::Version.new(to_s)
  end

  # The version as it was written: SemVer's <tt>1.0.0-beta.1</tt>, or
  # RubyGems' <tt>0.1.0.pre.2</tt> if it was parsed in that form. This is
  # what version.rb, tags, and CHANGELOG headings hold.
  def to_s
    @text || (@semver ? cargo : [*@release, *@prerelease].join("."))
  end

  # The version as RubyGems stores it: <tt>1.0.0.pre.beta.1</tt>. This is
  # what Gemfile.lock and the built package's file name hold. RubyGems
  # reads a hyphen as <tt>.pre.</tt> whatever follows it, so the label
  # <tt>pre</tt> becomes <tt>0.1.0.pre.pre.2</tt>.
  def rubygems
    to_gem_version.to_s
  end

  # The version as Cargo writes it, which is SemVer: <tt>0.1.0-pre.2</tt>.
  def cargo
    prerelease? ? "#{@release.join('.')}-#{@prerelease.join('.')}" : @release.join(".")
  end
end
