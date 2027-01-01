# frozen_string_literal: true

require "yaml"

# Checks what each gem requires of the other gems, as its needs.yml lists it
# (docs/contributors/design/repository.md, "A gem that depends on another
# gem"): the exact version of a gem with a Ruby API, and a range of a gem
# that only holds a library, which the one in the repository is in. And
# checks that Cutter, which publishes the gems of a release in the order of
# its settings, publishes each after those it requires, so that a gem can be
# installed from the moment it is published.
class NeedsCheck
  # Raised when a gem requires another wrongly, or is published before it;
  # the message lists each.
  class Failure < StandardError; end

  # A range of a library's releases, up to the next breaking one.
  RANGE = /\A~> (?:0\.\d+\.\d+|[1-9]\d*\.\d+)\z/

  # [gems] Every gem (FerroGem).
  # [published] The gems' names in the order that Cutter publishes them.
  def initialize(gems, published)
    @gems = gems.to_h { |gem| [gem.name, gem] }
    @published = published.each_with_index.to_h
  end

  # Raises Failure unless every gem requires the others rightly.
  def check!
    problems = @gems.each_value.flat_map { |gem| needs(gem).filter_map { |name, listed| problem(gem, @gems.fetch(name), listed) } }
    raise Failure, problems.join("\n") if problems.any?
  end

  private def needs(gem)
    file = File.join(gem.dir, gem.crate, "needs.yml")
    File.file?(file) ? YAML.safe_load_file(file) : {}
  end

  private def problem(gem, needed, listed)
    version = needed.spec.version
    if !right?(needed, listed, version)
      wanted = needed.library_only? ? "a range that #{version} is in, such as ~> #{version}" : "its exact version, #{version}"
      "#{gem.name} requires #{needed.name} #{listed}, and has to require #{wanted} (#{gem.crate}/needs.yml)"
    elsif @published.fetch(needed.name) > @published.fetch(gem.name)
      "#{gem.name} is published before #{needed.name}, which it requires; list #{needed.name} first in .config/cutter.yml"
    end
  end

  private def right?(needed, listed, version)
    return true if listed == version.to_s

    needed.library_only? && RANGE.match?(listed) && Gem::Requirement.new(listed).satisfied_by?(version)
  end
end
