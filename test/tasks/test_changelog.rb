# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

require "test_helper"
require "fileutils"
require "tmpdir"
require_relative "../../tasks/changelog"

# Tests how a gem's CHANGELOG.md is read: whether a version has its section.
class TestChangelog < Minitest::Test
  HEAD = "# Changelog\n\nReleases are tagged `ferro-demo/vX.Y.Z`.\n\n"

  def setup
    @dir = Dir.mktmpdir("changelog")
    @path = File.join(@dir, "CHANGELOG.md")
  end

  def teardown
    FileUtils.remove_entry(@dir)
  end

  def test_released_finds_a_versions_section
    File.write(@path, "#{HEAD}## [Unreleased]\n\n## [0.1.0.pre.2] - 2026-10-25\n\n- A thing.\n")
    changelog = Changelog.new(@path)

    assert changelog.released?("0.1.0.pre.2")
    refute changelog.released?("0.1.0")
  end
end
