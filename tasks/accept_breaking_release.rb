# frozen_string_literal: true

require "rubygems"
require_relative "compatible_releases"

# Cutter's record-command (.config/cutter.yml): as Cutter writes a gem's
# version in the commit that it releases, this has each gem that requires a
# range of that gem's releases require the range that the version begins,
# where the version is a breaking one and so outside the range
# (docs/contributors/design/repository.md, "A gem that depends on another
# gem"). The dependents build on the release in the repository, so the
# range they require follows it.
#
# It changes the needs.yml files and Gemfile.lock, which has each gem's
# requirements again. Cutter itself writes an exact version in both.
#
# Cutter runs it on a Ruby with no bundle, once for each gem that it
# releases, with the gem's tag prefix and its version in the environment.
class AcceptBreakingRelease
  # [name] The gem that is released, such as +ferro-std+.
  # [version] The version it is released as.
  def initialize(name, version)
    @name = name
    @version = Gem::Version.new(version)
  end

  # Writes the new range below +root+, and returns the files it changed.
  def write(root = Dir.pwd)
    needs = Dir.glob(File.join(root, "gems/*/ext/*/needs.yml"))
    [*needs, File.join(root, "Gemfile.lock")].select do |file|
      text = File.binread(file)
      accepted = text.gsub(range) { Regexp.last_match[:before] + accepting(Regexp.last_match[:range]) + Regexp.last_match[:after] }
      File.binwrite(file, accepted) unless accepted == text
    end
  end

  # A line with a range of the gem's releases, as a needs.yml writes it,
  # <tt>ferro-std: "~> 0.1.3"</tt>, or as Gemfile.lock does,
  # <tt>ferro-std (~> 0.1.3)</tt>.
  private def range
    /(?<before>^ *#{Regexp.escape(@name)}(?:: "| \())(?<range>~> [\d.]+)(?<after>"|\))/
  end

  private def accepting(range)
    Gem::Requirement.new(range).satisfied_by?(@version) ? range : CompatibleReleases.since(@version)
  end
end

if $PROGRAM_NAME == __FILE__
  name = ENV.fetch("CUTTER_TAG_PREFIX").delete_suffix("/")
  changed = AcceptBreakingRelease.new(name, ENV.fetch("CUTTER_VERSION")).write
  puts "#{changed.size} files require the releases from #{name} #{ENV.fetch('CUTTER_VERSION')} on" unless changed.empty?
end
