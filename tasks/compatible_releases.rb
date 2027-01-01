# frozen_string_literal: true

# What a gem's version says of the release before it, and the requirement
# that accepts every release up to the next breaking one
# (docs/contributors/design/repository.md, "The version of a gem that only
# holds a library"). A breaking release raises the first number from 1.0.0
# on, and the second before it, as Cutter counts
# (https://github.com/setdef/Cutter/blob/v3.4.0/docs/explanation/versions.md).
module CompatibleReleases
  # Whether +after+ is a breaking release for who has +before+, each a
  # Gem::Version.
  def self.broken?(before, after)
    line(before) != line(after)
  end

  # The requirement that accepts the breaking release +version+, such as
  # 0.2.0, and every later one that isn't breaking.
  def self.since(version)
    version.segments.first.zero? ? "~> #{version}" : "~> #{version.segments.first(2).join('.')}"
  end

  # The numbers that releases have alike between one breaking release and the
  # next.
  def self.line(version)
    major, minor = version.segments
    major.zero? ? [major, minor] : [major]
  end
  private_class_method :line
end
