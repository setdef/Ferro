# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

require "test_helper"
require "fileutils"
require "tmpdir"

# Ferro keeps no plans. CONTRIBUTING.md, "Writing things down", has a design
# decided while the code is built and recorded as it is, in a design
# document, and has unbuilt work stay in an issue. A plan written ahead of
# the code breaks that rule, and a file that cites one points a reader at a
# page that does not exist. This test holds both ends: git tracks nothing
# under docs/contributors/plan/, and no tracked file cites a plan of this
# repository, by a link into a plan folder or by "plan 017".
#
# Three things are left out. The released sections of a gem's CHANGELOG.md
# are never edited (CONTRIBUTING.md, "Writing things down"). A plan of
# another repository: a link to that repository, or the word Tokra within
# forty characters before the citation, marks it as that repository's. And
# this file, which holds the citations it seeds as fixtures.
class TestNoPlans < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)
  SELF = "test/tasks/test_no_plans.rb"
  PLAN_FOLDER = "docs/contributors/plan"

  # A link, or a path, into a plan folder.
  PLAN_PATH = %r{docs/contributors/plan\b|\.\./plan/|\(plan/|/plan/\d}

  # A reference such as "plan 17" or "plans 017 and 018".
  PLAN_NUMBER = /\bplans?\s+\d+\b/i

  # A link to a page of another repository, which this repository's plans
  # are not in. A link to this repository stays.
  OTHER_URL = %r{https?://(?!github\.com/setdef/Ferro\b)[^\s)>\]"']+}

  # How far before a citation the word Tokra marks it as that repository's.
  NAMING_REACH = 40

  WHERE_A_DESIGN_GOES = "Ferro keeps no plans. Record a design in docs/contributors/design/ as it is " \
    "built, and keep unbuilt work in an issue (CONTRIBUTING.md, \"Writing things down\")."

  # The paths under the plan folder that git tracks in +root+.
  private def tracked_plan_files(root)
    Dir.chdir(root) { `git ls-files -z -- #{PLAN_FOLDER}`.split("\0") }
  end

  # The released sections of a CHANGELOG.md are never edited, so only what
  # precedes its first one is read.
  private def readable_part(path, text)
    return text unless File.basename(path) == "CHANGELOG.md"

    text.split(/^## \[(?!Unreleased)/, 2).first
  end

  # The line numbers in +text+ that cite a plan of this repository.
  private def plan_citations(path, text)
    text = readable_part(path, text).gsub(OTHER_URL) { |url| url.gsub(/[^\n]/, " ") }
    paths = text.enum_for(:scan, PLAN_PATH).map { Regexp.last_match.begin(0) }
    numbers = text.enum_for(:scan, PLAN_NUMBER).filter_map do
      start = Regexp.last_match.begin(0)
      start unless text[([start - NAMING_REACH, 0].max)...start].match?(/Tokra/)
    end
    (paths + numbers).uniq.sort.map { |offset| text[0...offset].count("\n") + 1 }
  end

  private def in_a_repository
    Dir.mktmpdir("no-plans") do |dir|
      Dir.chdir(dir) { system("git", "init", "-q", out: File::NULL, err: File::NULL) or raise "git init failed" }
      yield dir
    end
  end

  def test_the_check_finds_a_tracked_plan
    in_a_repository do |dir|
      assert_empty tracked_plan_files(dir)
      FileUtils.mkdir_p(File.join(dir, PLAN_FOLDER))
      File.write(File.join(dir, PLAN_FOLDER, "001.md"), "# Plan\n")
      File.write(File.join(dir, "README.md"), "# Not a plan\n")
      Dir.chdir(dir) { system("git", "add", ".", exception: true) }

      assert_equal ["#{PLAN_FOLDER}/001.md"], tracked_plan_files(dir)
    end
  end

  def test_the_check_finds_a_link_into_a_plan_folder
    assert_equal [2], plan_citations("a.md", "See\n[the plan](docs/contributors/plan/017.md).\n")
    assert_equal [1], plan_citations("a.md", "[the plan](../plan/017.md)\n")
    assert_equal [1], plan_citations("a.md", "[the plan](plan/017.md)\n")
    assert_equal [1], plan_citations("a.md", "https://github.com/setdef/Ferro/blob/trunk/docs/contributors/plan/017.md\n")
  end

  def test_the_check_finds_a_plan_number
    assert_equal [1], plan_citations("a.rb", "# Decided in plan 017.\n")
    assert_equal [2], plan_citations("a.rb", "# Decided in\n# Plans 017 and 018.\n")
    assert_equal [1], plan_citations("a.rb", "# Decided in plan 17.\n")
  end

  def test_the_check_finds_a_citation_across_a_line_break
    assert_equal [2], plan_citations("a.md", "Decided in the\nplan\n017 of this repository.\n")
    assert_equal [1, 2], plan_citations("a.md", "Decided in [plan\n017](docs/contributors/plan/017.md).\n")
  end

  def test_a_plan_of_another_repository_is_left_alone
    assert_empty plan_citations("a.md", "Tokra's [plan\n068](https://github.com/setdef/Tokra/blob/trunk/doc/contributors/plan/068.md) says so.\n")
    assert_empty plan_citations("a.rb", "# Adapted from Tokra's tasks/setup.rb (setdef/Tokra, plans 073 and 074).\n")
    assert_empty plan_citations("a.rb", "# https://github.com/setdef/Tokra/blob/trunk/doc/contributors/plan/017.md\n")
  end

  def test_a_citation_far_from_the_word_tokra_is_not_another_repositorys
    far = "Tokra #{'x' * NAMING_REACH} plan 017\n"

    assert_equal [1], plan_citations("a.rb", far)
  end

  def test_the_word_plan_without_a_number_is_left_alone
    assert_empty plan_citations("a.rs", "//! While there is no plan to stabilize it, plans change.\n")
  end

  def test_released_changelog_sections_are_left_alone
    changelog = "# Changelog\n\n## [Unreleased]\n\n- A thing (plan 017).\n\n## [0.1.0] - 2026-01-01\n\n- Old (plan 003).\n"

    assert_equal [5], plan_citations("gems/demo/CHANGELOG.md", changelog)
    assert_equal [5, 9], plan_citations("gems/demo/NOTES.md", changelog)
  end

  def test_trunk_tracks_no_plan_file
    assert_empty tracked_plan_files(ROOT), WHERE_A_DESIGN_GOES
  end

  def test_no_tracked_file_cites_a_plan_of_this_repository
    files = Dir.chdir(ROOT) { `git ls-files -z`.split("\0") } - [SELF]
    refute_empty files
    offenders = files.filter_map do |path|
      full = File.join(ROOT, path)
      next unless File.file?(full)

      lines = plan_citations(path, File.binread(full).force_encoding(Encoding::UTF_8).scrub)
      "#{path}:#{lines.join(',')}" unless lines.empty?
    end

    assert_empty offenders, "these files cite a plan of this repository: #{WHERE_A_DESIGN_GOES}"
  end
end
