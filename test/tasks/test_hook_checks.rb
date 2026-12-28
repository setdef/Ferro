# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require_relative "../../tasks/hook_checks"

# Tests which checks the pre-push hook runs for each kind of change
# (docs/contributors/design/gate.md, "What the hook leaves to CI"): the
# repository's checks on every push, a changed gem's own fast checks, and
# a gem's desktop tests, packaging check, and option sets only for a
# change to a file the check reads and the gem's other checks don't.
class TestHookChecks < Minitest::Test
  # HookChecks reads a gem's short name, folder, needs (through Impact),
  # option sets on this system, and the files each set's build lacks.
  # +sets+ maps each set to the files only its build has.
  FakeGem = Data.define(:short_name, :needs, :sets) do
    def initialize(short_name:, needs: [], sets: {})
      super
    end

    def name
      "ferro-#{short_name}"
    end

    def dir
      File.join("gems", short_name)
    end

    def option_sets_on
      sets.keys
    end

    def absent_sigs(env)
      chosen = env.fetch("FERRO_OPTIONS", "").delete_prefix("#{short_name}:")
      sets.reject { |set, _| set == chosen }.values.flatten.map { |path| File.join(dir, path) }
    end

    def absent_code(_env)
      []
    end
  end

  URL = FakeGem.new(short_name: "url")
  KDL = FakeGem.new(short_name: "kdl", sets: { "v1" => %w[sig/ferro/kdl/v1.rbs] })
  GEMS = [URL, FakeGem.new(short_name: "urlpattern", needs: %w[url]), KDL].freeze

  def setup
    @root = Dir.mktmpdir("hook_checks")
  end

  def teardown
    FileUtils.rm_rf(@root)
  end

  private def checks(*paths, reason: nil)
    paths.each do |path|
      FileUtils.mkdir_p(File.dirname(File.join(@root, path)))
      File.write(File.join(@root, path), "")
    end
    HookChecks.new(Impact.new(paths:, gems: GEMS, reason:), root: @root)
  end

  private def every_task(found)
    found.static_tasks + found.other_tasks
  end

  # A change to one gem checks it, and leaves the gem that needs it, its
  # desktop tests, and its packaging to CI.
  def test_a_gem_s_change_runs_its_own_fast_checks_and_the_repository_s
    found = checks("gems/url/lib/ferro/url.rb")

    assert_equal [URL], found.gems
    assert_equal %w[rubocop:changed steep:url steep:no_untyped rdoc:check docs:placement:url pins:check], found.static_tasks
    assert_equal %w[
      compile:strict:url
      test:tooling
      test:core:url
      rbs:validate:url
      rbs:parity:url
      docs:visibility:url
      docs:pages:url
      reuse:lint
      rust:url
      rust:no_allows
    ], found.other_tasks
    assert_empty found.option_sets
  end

  # A push that changes many gems checks one in the hook, so that the hook's
  # work doesn't grow with them: the gem with the most changed files, and
  # of those the first in the gate's order. CI checks the others.
  def test_a_push_that_changes_several_gems_checks_the_one_with_the_most_changed_files
    assert_equal [KDL], checks("gems/url/Cargo.lock", "gems/kdl/Cargo.lock", "gems/kdl/src/lib.rs").gems
    assert_equal [URL], checks("gems/kdl/Cargo.lock", "gems/urlpattern/Cargo.lock", "gems/url/Cargo.lock").gems
  end

  def test_the_description_says_ci_checks_the_other_changed_gems
    assert_equal "the checks of kdl and the repository's, for 3 file(s) changed; " \
      "CI checks the 1 other changed gem(s) and runs every check the push can affect after it",
      checks("gems/url/Cargo.lock", "gems/kdl/Cargo.lock", "gems/kdl/src/lib.rs").description
  end

  # Each task runs in one of the hook's two rakes, never in both.
  def test_no_task_runs_in_both_rakes
    found = checks("gems/url/sig/url.rbs")

    assert_empty found.static_tasks & found.other_tasks
  end

  # rbs validate of every gem's signatures together reads a changed
  # signature beside every other gem's.
  def test_a_changed_signature_validates_every_gem_s_signatures_together
    assert_includes checks("gems/url/sig/url.rbs").other_tasks, "rbs:validate"
    refute_includes checks("gems/url/lib/ferro/url.rb").other_tasks, "rbs:validate"
  end

  def test_a_change_to_a_gem_s_desktop_tests_runs_them
    assert_includes checks("gems/url/test/desktop/test_clipboard.rb").other_tasks, "test:desktop:url"
  end

  # A desktop test the push deletes has nothing left to run.
  def test_a_deleted_desktop_test_runs_none
    found = HookChecks.new(Impact.new(paths: ["gems/url/test/desktop/test_clipboard.rb"], gems: GEMS), root: @root)

    refute_includes found.other_tasks, "test:desktop:url"
  end

  def test_a_change_to_what_a_gem_packages_runs_its_packaging_check
    %w[gems/url/ferro-url.gemspec gems/url/LICENSES/MIT.txt gems/url/LICENSE-DEPENDENCIES.md].each do |path|
      assert_includes checks(path).other_tasks, "package:check:url", path
    end
  end

  # An option set runs for a change to a file only its build reads.
  def test_a_change_to_a_file_only_an_option_set_s_build_has_checks_that_set
    assert_equal %w[kdl:v1], checks("gems/kdl/sig/ferro/kdl/v1.rbs").option_sets
    assert_empty checks("gems/kdl/sig/ferro/kdl.rbs").option_sets
  end

  # The tooling, what every gem builds with, and a path Impact sorts into
  # no gem get the repository's checks, the tooling's tests among them.
  def test_a_tooling_change_runs_the_repository_s_checks_alone
    ["tasks/gate.rake", "tasks/package_check.rb", "Gemfile", ".github/workflows/ci.yml", "vendor/magnus/x.rs", "tasks/ferro_gems.rb"].each do |path|
      found = checks(path)

      assert_empty found.gems, path
      assert_equal Impact::WHOLE.sort, every_task(found).sort, path
      assert_empty found.option_sets, path
    end
  end

  def test_a_push_with_no_base_runs_the_repository_s_checks_and_says_why
    found = HookChecks.new(Impact.new(paths: [], gems: GEMS, reason: "the push replaces no commit on the remote"), root: @root)

    assert_equal Impact::WHOLE.sort, every_task(found).sort
    assert_equal "the repository's checks, since the push replaces no commit on the remote; CI runs every check the push can affect after it",
      found.description
  end

  def test_the_description_names_the_gems_checked_and_leaves_the_rest_to_ci
    assert_equal "the checks of url and the repository's, for 2 file(s) changed; CI runs every check the push can affect after it",
      checks("gems/url/lib/ferro/url.rb", "docs/x.md").description
  end
end
