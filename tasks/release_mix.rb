# frozen_string_literal: true

# Releases of Ferro's gems that RubyGems can activate together, one of each
# gem, of which some are given and the rest are the first that fit, such as
# the oldest (CompatibilityCheck).
class ReleaseMix
  # Raised when no releases fit together; the message says what was missing.
  class Failure < StandardError; end

  # One release of a gem.
  class Release
    attr_reader :name, :version

    # [name] The gem's name.
    # [version] The release's Gem::Version.
    # [file] Answers the path of the release's precompiled gem, and may
    #   download it first.
    def initialize(name, version, &file)
      @name = name
      @version = version
      @source = file
    end

    def file
      @file ||= @source.call
    end

    # The Ferro gems it requires.
    def needs
      @needs ||= Gem::Package.new(file).spec.runtime_dependencies.select { |dependency| dependency.name.start_with?("ferro-") }
    end

    def to_s
      "#{name} #{version}"
    end
  end

  # [candidates] Answers the releases of a gem that may be chosen, by its
  #   name, the one to prefer first and each later one after it.
  def initialize(&candidates)
    @candidates = Hash.new { |all, name| all[name] = candidates.call(name) }
  end

  # The releases to activate for +given+, those among them: for each gem that
  # one of them requires, the first candidate that every other accepts.
  def of(given)
    chosen = given.to_h { |release| [release.name, release] }
    fixed = chosen.keys
    while (release, need = conflict(chosen))
      # Of two that don't fit, the one that is too old gives way to a later
      # release, so this ends.
      later = replacement(chosen, need) unless fixed.include?(need.name)
      later ||= after(release) unless fixed.include?(release.name)
      unless later
        raise Failure, "no release of #{need.name} that #{release} accepts (#{need.requirement}) goes with #{given.join(' and ')}"
      end

      chosen[later.name] = later
    end
    chosen.values
  end

  # A chosen release, and what it requires that isn't chosen, or that it
  # doesn't accept as chosen.
  private def conflict(chosen)
    chosen.each_value do |release|
      need = release.needs.find { |each| !chosen[each.name] || !each.requirement.satisfied_by?(chosen[each.name].version) }
      return [release, need] if need
    end
    nil
  end

  # The first candidate that +need+ accepts, later than the one chosen.
  private def replacement(chosen, need)
    had = chosen[need.name]
    @candidates[need.name].find { |each| (!had || each.version > had.version) && need.requirement.satisfied_by?(each.version) }
  end

  private def after(release)
    @candidates[release.name].find { |each| each.version > release.version }
  end
end
