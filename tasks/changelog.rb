# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

# A gem's CHANGELOG.md, as a release reads it.
#
# Each gem keeps a Keep a Changelog file whose Unreleased section collects
# changes since its last tag. Cutter dates that section and moves the
# links at release time (docs/contributors/design/repository.md,
# "Releasing through Cutter"); this class only reads the file, to say
# whether a version already has its section.
class Changelog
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
end
