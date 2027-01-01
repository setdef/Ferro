# frozen_string_literal: true

require_relative "ferro_gems"

# The +packages+ of Cutter's settings, written from the gemspecs: each gem's
# tag prefix and CHANGELOG, after those of the gems that it requires. Cutter
# publishes the gems of a release in that order, and a gem can be installed
# only once what it requires is there
# (docs/contributors/design/repository.md, "Publishing to RubyGems.org").
#
# Cutter reads the file from the commit that it releases, so the file is
# committed. Everything in it but the list is written by hand, and stays.
class CutterPackages
  # Raised when the settings have no list, or not the one the gems ask for;
  # the message says what to do.
  class Failure < StandardError; end

  # Cutter's settings, below the repository.
  FILE = File.join(".config", "cutter.yml")

  # The list, from its key to the last of its items.
  LIST = /^packages:\n(?:- .*\n(?: +.*\n)*)+/

  # [gemspecs] The path of every gem's gemspec, relative to the repository.
  # [file] The settings.
  def initialize(gemspecs = Dir.glob("gems/*/*.gemspec"), file = FILE)
    @gems = gemspecs.to_h { |path| [File.basename(path, ".gemspec"), path] }
    @file = file
  end

  # Writes the list into the settings.
  def write
    File.binwrite(@file, written)
  end

  # Raises Failure unless the settings have the list that #write writes.
  def check!
    return if File.binread(@file) == written.b

    raise Failure, "#{@file} doesn't list each gem after the gems it requires, as rake cutter:packages writes it; " \
      "run bundle exec rake cutter:packages"
  end

  private def written
    text = File.read(@file, encoding: "UTF-8")
    raise Failure, "#{@file} has no list of packages to write over" unless text.match?(LIST)

    text.sub(LIST) { "packages:\n#{ordered.map { |name| item(name) }.join}" }
  end

  private def item(name)
    "- prefix: #{name}/\n  changelog: #{File.dirname(@gems.fetch(name))}/CHANGELOG.md\n"
  end

  # The gems' names, each after those that its gemspec depends on, and
  # otherwise by the alphabet, so that the order changes only with a gem or a
  # dependency.
  private def ordered
    FerroGem.needed_first(:every_gem) { |name| ((name == :every_gem) ? @gems.keys : dependencies(name)).sort } - [:every_gem]
  end

  # The gems that the gem named +name+ depends on, by its gemspec.
  private def dependencies(name)
    Gem::Specification.load(@gems.fetch(name)).runtime_dependencies.map(&:name) & @gems.keys
  end
end
