# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

require "test_helper"
require "open3"
require "tmpdir"
require_relative "../../tasks/impact"

# Tests how the pre-push gate chooses its checks from the files a push
# changes (doc/contributors/design/gate.md, "What a push can affect"): each rule that sorts a path, what a selection runs,
# and how the base the push replaces is read from git.
class TestImpact < Minitest::Test
  # Impact reads only a gem's short name and folder.
  FakeGem = Data.define(:short_name) do
    def dir
      File.join("gems", short_name)
    end
  end

  GEMS = %w[url idna arboard].map { |name| FakeGem.new(name) }.freeze

  private def impact(*paths)
    Impact.new(paths:, gems: GEMS)
  end

  private def selected(*paths)
    impact(*paths).gems.map(&:short_name)
  end

  def test_a_change_inside_one_gem_selects_that_gem_alone
    assert_equal %w[url], selected("gems/url/lib/ferro/url.rb", "gems/url/ext/ferro_url/src/lib.rs")
    refute_predicate impact("gems/url/lib/ferro/url.rb"), :full?
  end

  def test_changes_in_two_gems_select_both_in_the_gates_order
    assert_equal %w[url arboard], selected("gems/arboard/CHANGELOG.md", "gems/url/Cargo.lock")
  end

  # Every gem carries the same patched magnus, so a change to one copy is
  # one every gem is meant to share.
  def test_a_vendored_crate_runs_every_check
    result = impact("gems/url/lib/ferro/url.rb", "gems/idna/vendor/magnus/src/lib.rs")

    assert_predicate result, :full?
    assert_includes result.reason, "gems/idna/vendor/magnus/src/lib.rs"
  end

  # A folder under gems/ that no FerroGem describes has no tasks.
  def test_a_folder_under_gems_that_is_no_gem_runs_every_check
    assert_predicate impact("gems/newgem/lib/ferro/newgem.rb"), :full?
    assert_predicate impact("gems/urls/README.rdoc"), :full?
  end

  def test_documents_select_no_gem_and_run_only_the_repository_s_checks
    paths = %w[
      doc/contributors/design/gate.md
      .agents/skills/bind-crate/SKILL.md
      .claude/skills/bind-crate
      README.md
      AGENTS.md
      CLAUDE.md
      CONTRIBUTING.md
      SECURITY.md
    ]
    result = impact(*paths)

    refute_predicate result, :full?
    assert_empty result.gems
    assert_equal Impact::WHOLE, result.tasks
  end

  # The tooling and everything else every gem's checks run on, and any
  # path no rule names.
  def test_shared_tooling_and_unknown_paths_run_every_check
    %w[
      tasks/gate.rake
      tasks/ferro_gems.rb
      Rakefile
      Gemfile
      Gemfile.lock
      mise.toml
      mise.ruby40.toml
      .githooks/pre-push
      .github/workflows/ci.yml
      test/tasks/test_impact.rb
      test/test_helper.rb
      bin/setup
      .rubocop.yml
      vendor/goodcop/base.yml
      Steepfile
      rbs_exceptions.rb
      clippy_exceptions.rb
      rustfmt.toml
      REUSE.toml
      LICENSES/MIT.txt
      .config/mise/windows-x64.env
      .pre-commit-config.yaml
      .gitignore
      docs/new.md
      README.rdoc
      doc
    ].each do |path|
      result = impact("gems/url/lib/ferro/url.rb", path)

      assert_predicate result, :full?, path
      assert_includes result.reason, path
    end
  end

  def test_a_full_impact_runs_the_whole_gate_and_the_whole_test_task
    result = impact("tasks/gate.rake")

    assert_equal %w[default], result.tasks
    assert_equal %w[test], result.test_tasks
  end

  def test_no_change_at_all_runs_only_the_repository_s_checks
    assert_equal Impact::WHOLE, impact.tasks
  end

  # Each of the gate's checks, cut to the gems selected: the per-gem
  # tasks in the gate's order, each check's whole-repository tasks once.
  def test_a_selection_runs_each_check_for_its_gems_and_the_repository_s_checks_once
    tasks = impact("gems/url/lib/ferro/url.rb", "gems/idna/README.rdoc").tasks

    assert_equal %w[
      compile:strict:url
      compile:strict:idna
      test:tooling
      test:url
      test:idna
      rubocop:changed
      steep:url
      steep:idna
      steep:no_untyped
      rbs:validate:url
      rbs:validate:idna
      rbs:parity:url
      rbs:parity:idna
      rdoc:check
      docs:placement:url
      docs:placement:idna
      docs:visibility:url
      docs:visibility:idna
      reuse:lint
      rust:url
      rust:idna
      rust:no_allows
      pins:check
      package:check:url
      package:check:idna
    ], tasks
  end

  def test_the_tests_alone_run_the_tooling_s_and_each_selected_gem_s
    assert_equal %w[test:tooling test:url], impact("gems/url/lib/ferro/url.rb").test_tasks
    assert_equal %w[test:tooling], impact("README.md").test_tasks
  end

  def test_the_whole_repository_s_checks_are_every_check_that_names_no_gem
    assert_equal Impact::CHECKS.values.flatten.uniq.grep_v(/%s/), Impact::WHOLE
  end

  # RuboCop judges each file alone, so it inspects only those the push
  # changed, and only those it would inspect in a whole run.
  def test_rubocop_inspects_the_changed_files_that_still_exist
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(File.join(dir, "gems/url/lib"))
      File.write(File.join(dir, "gems/url/lib/kept.rb"), "")
      result = impact("gems/url/lib/kept.rb", "gems/url/lib/deleted.rb")

      assert_equal %w[--force-exclusion --only-recognized-file-types gems/url/lib/kept.rb], result.rubocop_arguments(dir)
      assert_empty impact("gems/url/lib/deleted.rb").rubocop_arguments(dir)
    end
  end

  def test_a_selection_says_which_gems_it_checks_and_why
    assert_includes impact("gems/url/a.rb", "gems/idna/b.rb").description, "url and idna"
    assert_includes impact("README.md").description, "no gem"
    assert_includes impact("tasks/gate.rake").description, "every check, since tasks/gate.rake"
  end

  # The base: what the push replaces on the remote, read from git.
  class Between < Minitest::Test
    GIT = { "GIT_CONFIG_GLOBAL" => File::NULL, "GIT_CONFIG_NOSYSTEM" => "1" }.freeze

    def setup
      @repo = File.realpath(Dir.mktmpdir("impact"))
      git("init", "--quiet", "--initial-branch", "trunk")
      @base = commit("gems/url/lib/a.rb" => "one", "gems/idna/lib/b.rb" => "one")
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

    private def between(base)
      Impact.between(base, gems: GEMS, chdir: @repo)
    end

    def test_it_selects_the_gems_the_commits_since_the_base_change
      commit("gems/url/lib/a.rb" => "two")
      commit("gems/url/lib/c.rb" => "new")

      result = between(@base)

      assert_equal %w[url], result.gems.map(&:short_name)
      assert_equal %w[gems/url/lib/a.rb gems/url/lib/c.rb], result.paths
    end

    # A file moved out of a gem changes that gem as well as its new place.
    def test_a_moved_file_counts_where_it_was_and_where_it_went
      git("mv", "gems/idna/lib/b.rb", "gems/url/lib/b.rb")
      git("commit", "--quiet", "--message", "move")

      assert_equal %w[url idna], between(@base).gems.map(&:short_name)
    end

    def test_a_deleted_file_counts_for_its_gem
      git("rm", "--quiet", "gems/idna/lib/b.rb")
      git("commit", "--quiet", "--message", "delete")

      assert_equal %w[idna], between(@base).gems.map(&:short_name)
    end

    def test_no_base_runs_every_check
      [nil, ""].each do |base|
        result = between(base)

        assert_predicate result, :full?
        assert_includes result.reason, "no commit"
      end
    end

    def test_a_base_the_clone_does_not_have_runs_every_check
      result = between("1" * 40)

      assert_predicate result, :full?
      assert_includes result.reason, "is not a commit here"
    end

    # A push that does not fast-forward the base replaces commits the
    # diff would not show.
    def test_a_base_the_push_does_not_build_on_runs_every_check
      git("checkout", "--quiet", "-b", "other")
      other = commit("gems/idna/lib/b.rb" => "elsewhere")
      git("checkout", "--quiet", "trunk")
      commit("gems/url/lib/a.rb" => "two")

      result = between(other)

      assert_predicate result, :full?
      assert_includes result.reason, "does not build on"
    end
  end
end
