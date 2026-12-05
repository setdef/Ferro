# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

# A gem's CHANGELOG.md, as a release reads it.
#
# Each gem keeps a Keep a Changelog file whose Unreleased section collects
# changes since its last tag. Cutter dates that section and moves the
# links at release time (docs/contributors/design/repository.md,
# "Releasing through Cutter"); this class only reads the file, to say
# whether a release has an entry to publish and whether a version already
# has its section.
class Changelog
  # Raised when the file cannot be read as a CHANGELOG; the message says what
  # to fix.
  class Failure < StandardError; end

  # The Unreleased heading.
  UNRELEASED = /^## \[Unreleased\][^\n]*\n/

  # Where a section ends: the next version heading or the link definitions.
  SECTION_END = /^## \[|^\[[^\]]+\]: /

  # The Unreleased link at the bottom of the file, which names the GitHub
  # repository. Cutter moves it when it records a release, so a gem
  # without one cannot be released.
  UNRELEASED_LINK = %r{^\[Unreleased\]: (https://github\.com/[^/\s]+/[^/\s]+)/\S*$}

  # [path] The CHANGELOG.md to read.
  def initialize(path)
    @path = path
  end

  # Whether the file has a section for +version+.
  def released?(version)
    File.read(@path).match?(/^## \[#{Regexp.escape(version.to_s)}\]/)
  end

  # Whether the Unreleased section lists an entry, in the file or in
  # +content+, the file's text at another commit.
  def entries?(content = File.read(@path))
    unreleased(content).match?(/^- /)
  end

  # The Unreleased section's body.
  private def unreleased(content)
    heading = content.match(UNRELEASED) or raise Failure, "#{@path} has no ## [Unreleased] section"
    rest = content[(heading.end(0))..]
    rest[0...(rest.index(SECTION_END) || rest.length)]
  end
end
