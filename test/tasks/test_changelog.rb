# frozen_string_literal: true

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
    changelog = Changelog.read(@path)

    assert changelog.released?("0.1.0.pre.2")
    refute changelog.released?("0.1.0")
  end

  def test_unreleased_entries_are_the_list_items_under_unreleased_with_their_headings
    changelog = Changelog.new(<<~MARKDOWN)
      #{HEAD}## [Unreleased]

      ### Added

      - `Url#join`.
      - **Breaking:** `Url.parse` raises `ParseError`.

      ### Fixed

      * A panic on an empty host.

      ## [0.1.0] - 2026-10-25

      ### Added

      - `Url.parse`.
    MARKDOWN

    assert_equal [
      Changelog::Entry.new(heading: "Added", text: "`Url#join`."),
      Changelog::Entry.new(heading: "Added", text: "**Breaking:** `Url.parse` raises `ParseError`."),
      Changelog::Entry.new(heading: "Fixed", text: "A panic on an empty host."),
    ], changelog.unreleased_entries
  end

  # An entry runs on over its indented lines and the text right after it,
  # as Markdown reads a list item, and ends at a blank line followed by text
  # that isn't indented.
  def test_an_entry_holds_the_lines_markdown_counts_as_part_of_it
    changelog = Changelog.new(<<~MARKDOWN)
      ## [Unreleased]

      ### Changed

      - `Url#host` answers `nil`
      for a URL with no host.

        It used to answer `""`.
      - Another.

      A paragraph, which is no entry.
    MARKDOWN

    assert_equal ["`Url#host` answers `nil`\nfor a URL with no host.\n\n  It used to answer `\"\"`.", "Another."],
      changelog.unreleased_entries.map(&:text)
  end

  # Cutter skips every line of an HTML comment and of a fenced code block
  # (Cutter's docs/explanation/versions.md, "What Cutter reads").
  def test_a_list_item_in_a_comment_or_a_code_block_is_no_entry
    changelog = Changelog.new(<<~MARKDOWN)
      ## [Unreleased]

      ### Fixed

      <!--
      - Hidden.
      -->
      ```markdown
      - Shown as code.
      ```
      - Counted.
    MARKDOWN

    assert_equal ["Counted."], changelog.unreleased_entries.map(&:text)
  end

  def test_a_changelog_with_nothing_unreleased_has_no_entries
    assert_empty Changelog.new("#{HEAD}## [Unreleased]\n\n## [0.1.0] - 2026-10-25\n\n- A thing.\n").unreleased_entries
    assert_empty Changelog.new(HEAD).unreleased_entries
  end

  # Cutter counts an entry under Removed as breaking, with or without the
  # marker, and any other entry only with the marker at its start.
  def test_an_entry_is_breaking_under_removed_or_with_the_marker_at_its_start
    assert_predicate Changelog::Entry.new(heading: "Removed", text: "`Url#old`."), :breaking?
    assert_predicate Changelog::Entry.new(heading: "Changed", text: "**Breaking:** `Url#host` answers `nil`."), :breaking?
    refute_predicate Changelog::Entry.new(heading: "Changed", text: "`Url#host` answers `nil`. **Breaking:** it did not."), :breaking?
    refute_predicate Changelog::Entry.new(heading: "Fixed", text: "A panic."), :breaking?
  end
end
