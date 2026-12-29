# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "open3"
require "rbconfig"
require "tmpdir"
require_relative "../../tasks/checked_runs"

# Tests how a CI run on trunk finds each gem's base from the records
# earlier runs kept, and what it then checks
# (docs/contributors/design/gate.md, "What a trunk run checks"), against
# a repository of its own.
class TestCheckedRuns < Minitest::Test
  # CheckedRuns, Impact, and MacosChecks read only a gem's short name,
  # record number, name, folder, platforms it builds on, option sets on a
  # platform, and whether it can reach a display server.
  FakeGem = Data.define(:short_name, :record_number, :display, :needs) do
    def initialize(short_name:, record_number:, display:, needs: [])
      super
    end

    def name
      "ferro-#{short_name}"
    end

    def dir
      File.join("gems", short_name)
    end

    def built_on?(_platform)
      true
    end

    def option_sets_on(_platform)
      []
    end
  end

  # The numbers are neither the gems' places nor close together.
  NUMBERS = { "url" => 0, "idna" => 5, "arboard" => 91 }.freeze
  GEMS = NUMBERS.map { |short_name, record_number| FakeGem.new(short_name:, record_number:, display: short_name == "arboard") }.freeze
  GIT = { "GIT_CONFIG_GLOBAL" => File::NULL, "GIT_CONFIG_NOSYSTEM" => "1" }.freeze

  def setup
    @repo = File.realpath(Dir.mktmpdir("checked-runs"))
    git("init", "--quiet", "--initial-branch", "trunk")
    @first = commit("gems/url/lib/a.rb" => "one", "gems/idna/lib/b.rb" => "one", "gems/arboard/lib/c.rb" => "one")
  end

  def teardown
    FileUtils.rm_rf(@repo)
  end

  private def git(*)
    settings = %w[user.name=ferro user.email=ferro@localhost commit.gpgSign=false].flat_map { |setting| ["-c", setting] }
    printed, status = Open3.capture2e(GIT, "git", *settings, *, chdir: @repo)

    assert_predicate status, :success?, printed
    printed.strip
  end

  private def commit(files)
    files.each do |path, text|
      FileUtils.mkdir_p(File.dirname(File.join(@repo, path)))
      File.write(File.join(@repo, path), text)
    end
    git("add", "--all")
    git("commit", "--quiet", "--message", "change")
    git("rev-parse", "HEAD")
  end

  # An artifact as GitHub's listing gives it.
  private def record(sha, *gems, branch: "trunk", fork: false, expired: false, name: nil)
    {
      "name" => name || "checked #{gems.sum { |gem| 1 << NUMBERS.fetch(gem) }.to_s(16)}",
      "expired" => expired,
      "workflow_run" => { "head_branch" => branch, "head_sha" => sha, "head_repository_id" => fork ? 2 : 1, "repository_id" => 1 },
    }
  end

  private def bases(*artifacts)
    CheckedRuns.new("artifacts" => artifacts).bases(gems: GEMS, chdir: @repo)
  end

  private def outputs(*artifacts)
    CheckedRuns.new("artifacts" => artifacts).outputs(gems: GEMS, chdir: @repo)
  end

  def test_each_gem_s_base_is_the_newest_commit_whose_run_checked_it
    second = commit("gems/url/lib/a.rb" => "two")
    commit("gems/idna/lib/b.rb" => "three")

    assert_equal({ "url" => second, "idna" => @first, "arboard" => @first },
      bases(record(@first, "url", "idna", "arboard"), record(second, "url")))
  end

  # The listing's order is GitHub's, which follows when each artifact was
  # made, not the commits: the history decides which is newest.
  def test_the_history_decides_which_commit_is_newest_whatever_the_listing_s_order
    second = commit("gems/url/lib/a.rb" => "two")

    assert_equal({ "url" => second }, bases(record(second, "url"), record(@first, "url")))
    assert_equal({ "url" => second }, bases(record(@first, "url"), record(second, "url")))
  end

  # A record of a run that did not build on the commit checked, of
  # another branch, of a fork's pull request, an expired one, and an
  # artifact that is not a record all count for nothing.
  def test_only_a_live_record_of_a_run_on_trunk_that_the_head_builds_on_counts
    git("checkout", "--quiet", "-b", "other")
    other = commit("gems/url/lib/a.rb" => "elsewhere")
    git("checkout", "--quiet", "trunk")
    commit("gems/url/lib/a.rb" => "two")

    assert_empty bases(
      record(other, "url"),
      record(@first, "url", branch: "other"),
      record(@first, "url", fork: true),
      record(@first, "url", expired: true),
      record(@first, name: "release"),
      record(@first, name: "checked-url"),
    )
  end

  # A record's name is the hex of a bitmap with a bit for each gem checked,
  # at the gem's record number: 1, 32, and 2 to the 91st.
  def test_a_record_s_name_holds_each_gem_s_bit_at_its_record_number
    everything = record(@first, name: "checked 80000000000000000000021")

    assert_equal({ "url" => @first, "idna" => @first, "arboard" => @first }, bases(everything))
    assert_equal({ "idna" => @first }, bases(record(@first, name: "checked 20")))
  end

  # A record whose name lists the gems' short names counts for nothing.
  def test_a_name_that_is_not_one_bitmap_is_no_record
    assert_empty bases(
      record(@first, name: "checked url idna arboard"),
      record(@first, name: "checked url"),
      record(@first, name: "checked 1 20"),
      record(@first, name: "checked"),
    )
  end

  def test_the_run_names_its_record_for_the_gems_it_checks
    commit("gems/idna/lib/b.rb" => "two", "gems/arboard/lib/c.rb" => "two")

    assert_equal "80000000000000000000020", outputs(record(@first, "url", "idna", "arboard")).fetch("record")
  end

  def test_a_run_that_checks_no_gem_names_no_record
    commit("docs/x.md" => "notes")

    assert_equal "", outputs(record(@first, "url", "idna", "arboard")).fetch("record")
  end

  def test_a_run_checks_the_gems_changed_since_their_own_bases
    second = commit("gems/url/lib/a.rb" => "two")
    commit("gems/arboard/lib/c.rb" => "two", "docs/x.md" => "notes")

    result = outputs(record(@first, "url", "idna", "arboard"), record(second, "url"))

    assert_equal "url=#{second} idna=#{@first} arboard=#{@first}", result.fetch("bases")
    assert_equal "arboard", result.fetch("checked")
    assert_equal "arboard", result.fetch("built")
    assert_includes result.fetch("summary"), "since each gem's base"
  end

  # A gem whose base is older than a change to what every gem shares is
  # checked, and one checked since that change is not.
  def test_a_shared_change_checks_each_gem_whose_base_is_older_than_it
    commit("Rakefile" => "changed")
    commit("gems/url/lib/a.rb" => "two")
    third = git("rev-parse", "HEAD")

    result = outputs(record(@first, "url", "idna", "arboard"), record(third, "idna"))

    assert_equal "url arboard", result.fetch("checked")
  end

  def test_a_gem_no_record_names_gets_every_check
    commit("docs/x.md" => "notes")

    assert_equal "idna", outputs(record(@first, "url", "arboard")).fetch("checked")
  end

  def test_with_no_records_the_run_checks_every_gem
    result = outputs

    assert_equal "", result.fetch("bases")
    assert_equal "url idna arboard", result.fetch("checked")
    assert_equal "true", result.fetch("macos")
    assert_includes result.fetch("summary"), "every check"
  end

  # The Wayland pass runs the tests of a gem the run tests only where they
  # can reach a display server.
  def test_the_wayland_pass_takes_the_gems_the_run_tests_that_can_reach_a_display
    assert_equal "arboard", outputs.fetch("wayland")
    commit("gems/idna/lib/b.rb" => "two")

    assert_equal "", outputs(record(@first, "url", "idna", "arboard")).fetch("wayland")
    commit("gems/arboard/lib/c.rb" => "two")

    assert_equal "arboard", outputs(record(@first, "url", "idna", "arboard")).fetch("wayland")
  end

  # A run whose changes reach no check only macOS can show holds no macOS
  # runner (docs/contributors/design/gate.md, "The macOS job").
  def test_a_run_that_reaches_no_macos_check_says_so
    commit("docs/x.md" => "notes")

    assert_equal "false", outputs(record(@first, "url", "idna", "arboard")).fetch("macos")
  end

  # The choose_gems job runs the file with the pages of the listing GitHub
  # gave, or with none, and adds what it prints to the job's outputs.
  def test_the_script_prints_one_output_a_line_for_any_number_of_listings
    pages = %w[1.json 2.json].map { |name| File.join(@repo, name) }
    pages.each { |page| File.write(page, JSON.generate("artifacts" => [])) }

    [[], pages].each { |listings| assert_outputs(listings) }
  end

  private def assert_outputs(listings)
    printed, status = Open3.capture2e(RbConfig.ruby, "tasks/checked_runs.rb", *listings, chdir: File.expand_path("../..", __dir__))

    assert_predicate status, :success?, printed
    assert_equal %w[bases checked wayland built record macos summary], printed.lines.map { |line| line[/\A\w+(?==)/] }
  end
end
