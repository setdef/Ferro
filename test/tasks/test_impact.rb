# frozen_string_literal: true

require "test_helper"
require "open3"
require "tmpdir"
require_relative "../../tasks/impact"
require_relative "../../tasks/option_set_check"

# Tests how the pre-push gate chooses its checks from the files a push
# changes (docs/contributors/design/gate.md, "What a push can affect"): each rule that sorts a path, what a selection runs,
# and how the base the push replaces is read from git.
class TestImpact < Minitest::Test
  # Impact reads only a gem's short name, name, folder, and needs.
  FakeGem = Data.define(:short_name, :needs) do
    def initialize(short_name:, needs: [])
      super
    end

    def name
      "ferro-#{short_name}"
    end

    def dir
      File.join("gems", short_name)
    end
  end

  GEMS = %w[url idna arboard].map { |name| FakeGem.new(short_name: name) }.freeze
  PATTERN_GEMS = [*GEMS, FakeGem.new(short_name: "urlpattern", needs: %w[url])].freeze

  # A Gemfile.lock cut down to its shape: two gems of this repository's,
  # RuboCop and Steep with dependencies of their own, and minitest's prism.
  LOCK = <<~LOCK
    PATH
      remote: gems/url
      specs:
        ferro-url (0.4.0)
          rb_sys (~> 0.9.129)

    PATH
      remote: gems/idna
      specs:
        ferro-idna (0.2.1)
          rb_sys (~> 0.9.129)

    GEM
      remote: https://rubygems.org/
      specs:
        ffi (1.17.4)
        ffi (1.17.4-arm64-darwin)
        minitest (6.0.1)
          prism (~> 1.5)
        parser (3.3.12.0)
        prism (1.9.0)
        rb_sys (0.9.130)
        rubocop (1.84.2)
          parser (>= 3.3.0.2)
        steep (2.1.0)
          parser (>= 3.2)

    PLATFORMS
      arm64-darwin
      ruby

    DEPENDENCIES
      ferro-idna!
      ferro-url!
      minitest (~> 6.0)
      rubocop (~> 1.84.0)
      steep (~> 2.1.0)

    CHECKSUMS
      ferro-idna (0.2.1)
      ferro-url (0.4.0)
      ffi (1.17.4) sha256=aa
      ffi (1.17.4-arm64-darwin) sha256=bb
      minitest (6.0.1) sha256=cc
      parser (3.3.12.0) sha256=dd
      prism (1.9.0) sha256=ee
      rb_sys (0.9.130) sha256=ff
      rubocop (1.84.2) sha256=11
      steep (2.1.0) sha256=22

    BUNDLED WITH
      4.0.0
  LOCK

  private def impact(*paths, lockfiles: nil, texts: {})
    texts = texts.merge("Gemfile.lock" => lockfiles) if lockfiles
    Impact.new(paths:, gems: GEMS, texts:)
  end

  # An Impact for a push that changes Gemfile.lock alone, from LOCK to LOCK
  # with each pair of +edits+ replaced.
  private def locked(*edits)
    changed = edits.each_slice(2).reduce(LOCK) do |text, (from, to)|
      raise "#{from.inspect} is not in LOCK" unless text.include?(from)

      text.sub(from, to)
    end
    impact("Gemfile.lock", lockfiles: [LOCK, changed])
  end

  private def selected(*paths)
    impact(*paths).gems.map(&:short_name)
  end

  def test_a_change_inside_one_gem_selects_that_gem_alone
    assert_equal %w[url], selected("gems/url/lib/ferro/url.rb", "gems/url/ext/ferro_url/src/lib.rs")
    refute_predicate impact("gems/url/lib/ferro/url.rb"), :full?
  end

  # ferro-urlpattern loads ferro-url, so its checks run when url's files
  # change, and not the other way round.
  def test_a_change_to_a_needed_gem_selects_the_gems_that_need_it
    assert_equal %w[url urlpattern], Impact.new(paths: ["gems/url/lib/ferro/url.rb"], gems: PATTERN_GEMS).gems.map(&:short_name)
    assert_equal %w[urlpattern], Impact.new(paths: ["gems/urlpattern/lib/ferro/urlpattern.rb"], gems: PATTERN_GEMS).gems.map(&:short_name)
    assert_equal %w[idna], Impact.new(paths: ["gems/idna/lib/ferro/idna.rb"], gems: PATTERN_GEMS).gems.map(&:short_name)
  end

  # A gem's documents and tests are read by its own checks alone
  # (Impact::OWN_FILES), so a change to them in a needed gem checks that gem
  # and not the gems that need it, whose checks read its code.
  def test_a_needed_gem_s_documents_and_tests_check_that_gem_alone
    own = %w[gems/url/docs/contributors/design.md gems/url/test/test_url.rb gems/url/README.rdoc gems/url/CHANGELOG.md]
    own.each do |path|
      assert_equal %w[url], Impact.new(paths: [path], gems: PATTERN_GEMS).gems.map(&:short_name), path
    end
    code = %w[
      gems/url/lib/ferro/url.rb
      gems/url/sig/url.rbs
      gems/url/ext/ferro_url/needs.yml
      gems/url/ferro-url.gemspec
      gems/url/Cargo.lock
      gems/url/LICENSES/MIT.txt
      gems/url/test.rb
      gems/url/docs.md
]
    code.each do |path|
      assert_equal %w[url urlpattern], Impact.new(paths: [path], gems: PATTERN_GEMS).gems.map(&:short_name), path
    end
  end

  # rbs validate of every gem at once reads the signatures together, so a
  # change to any of them runs it, in the hook and in the one part of CI's
  # gate that runs the repository's checks, as does a full run in parts.
  def test_a_change_to_signatures_validates_every_gem_s_together
    changed = impact("gems/url/sig/url.rbs")

    assert_includes changed.tasks, "rbs:validate"
    assert_includes changed.tasks, "rbs:validate:url"
    assert_includes changed.tasks_for(GEMS, repository: true), "rbs:validate"
    refute_includes changed.tasks_for(GEMS, repository: false), "rbs:validate"
    assert_includes Impact.new(paths: [], gems: GEMS, reason: "x").tasks_for(GEMS, repository: true), "rbs:validate"
    assert_includes impact("tasks/rbs.rake").tasks_for(GEMS, repository: true), "rbs:validate"
  end

  def test_a_change_to_no_signature_validates_no_gem_s_with_the_others
    unchanged = impact("gems/url/lib/ferro/url.rb", "gems/url/README.rdoc")

    refute_includes unchanged.tasks, "rbs:validate"
    refute_includes unchanged.tasks_for(GEMS, repository: true), "rbs:validate"
  end

  # A gem's entry in FERRO_GEMS says which signature files rbs validate
  # reads and which libraries it loads.
  def test_a_changed_entry_in_the_list_of_gems_validates_every_gem_s_signatures_together
    list = %(FERRO_GEMS = [\n  FerroGem.new(\n    short_name: "url"\n  )\n].freeze\n)
    changed = list.sub(%("url"\n), %("url",\n    needs: []\n))

    assert_includes impact("tasks/ferro_gems.rb", texts: { "tasks/ferro_gems.rb" => [list, changed] }).tasks, "rbs:validate"
  end

  def test_a_merged_impact_validates_the_signatures_any_part_changed
    with_signatures = Impact.new(paths: ["gems/url/sig/url.rbs"], gems: GEMS)
    without = Impact.new(paths: ["gems/idna/lib/a.rb"], gems: GEMS)
    full = Impact.new(paths: [], gems: GEMS, reason: "x")

    [with_signatures, full].each do |part|
      merged = Impact.new(paths: [], gems: GEMS, parts: [[without, GEMS.first(1)], [part, GEMS.drop(1)]])

      assert_includes merged.tasks_for(GEMS, repository: true), "rbs:validate"
    end
  end

  # CI's run merges each base's Impact, whose gems already hold the gems
  # that need a changed gem, so the merge adds none.
  def test_a_merged_impact_checks_no_dependent_its_parts_left_out
    part = Impact.new(paths: ["gems/url/README.rdoc"], gems: PATTERN_GEMS)

    assert_equal %w[url], Impact.new(paths: [], gems: PATTERN_GEMS, parts: [[part, PATTERN_GEMS]]).gems.map(&:short_name)
  end

  # ferro-urlpattern loads ferro-url, which loads ferro-idna, so its checks
  # run when idna's files change.
  def test_a_change_to_a_gem_selects_the_gems_that_need_it_through_another
    chain = [
      FakeGem.new(short_name: "idna"),
      FakeGem.new(short_name: "url", needs: %w[idna]),
      FakeGem.new(short_name: "urlpattern", needs: %w[url]),
    ]
    selected = Impact.new(paths: ["gems/idna/lib/ferro/idna.rb"], gems: chain).gems

    assert_equal %w[idna url urlpattern], selected.map(&:short_name)
  end

  def test_changes_in_two_gems_select_both_in_the_gates_order
    assert_equal %w[url arboard], selected("gems/arboard/CHANGELOG.md", "gems/url/Cargo.lock")
  end

  # A gem's vendor folder is part of its package, and its patched crates
  # are written there from the repository's vendor/ and ignored, so what
  # git tracks there is the gem's own, which its compile and packaging
  # check read, and those of the gems that need it.
  def test_a_file_in_a_gem_s_vendor_folder_checks_that_gem_and_the_gems_that_need_it
    %w[gems/url/vendor/REUSE.toml gems/url/vendor/magnus_url/src/lib.rs].each do |path|
      result = Impact.new(paths: [path], gems: PATTERN_GEMS)

      refute_predicate result, :full?, path
      assert_equal %w[url urlpattern], result.gems.map(&:short_name), path
    end
  end

  # A folder under gems/ that no FerroGem describes has no tasks.
  def test_a_folder_under_gems_that_is_no_gem_runs_every_check
    assert_predicate impact("gems/newgem/lib/ferro/newgem.rb"), :full?
    assert_predicate impact("gems/urls/README.rdoc"), :full?
  end

  def test_documents_select_no_gem_and_run_only_the_repository_s_checks
    paths = %w[
      docs/contributors/design/gate.md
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

  # Cutter's settings are read by Cutter's jobs in CI and by the tooling's
  # tests, which every push runs, and by no gem's check.
  def test_cutter_s_settings_select_no_gem_and_run_only_the_repository_s_checks
    result = impact(".config/cutter.yml")

    refute_predicate result, :full?
    assert_empty result.gems
    assert_equal Impact::WHOLE, result.tasks
  end

  # Only test:tooling, which every push runs, runs the tooling's tests,
  # and GitHub runs the crate watch apart from CI (TestGateAffected holds
  # both to that).
  def test_tooling_tests_and_a_workflow_ci_does_not_run_select_no_gem_and_run_only_the_repository_s_checks
    result = impact("test/tasks/test_impact.rb", "test/test_helper.rb", "test/skills/test_skills.rb",
      ".github/workflows/crate-watch.yml")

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
      .github/workflows/new.yml
      test/.rubocop.yml
      bin/setup
      .rubocop.yml
      vendor/goodcop/base.yml
      Steepfile
      rustfmt.toml
      REUSE.toml
      LICENSES/MIT.txt
      .config/mise/windows-x64.env
      .pre-commit-config.yaml
      doc/new.md
      README.rdoc
      doc
    ].each do |path|
      result = impact("gems/url/lib/ferro/url.rb", path)

      assert_predicate result, :full?, path
      assert_includes result.reason, path
    end
  end

  # A file in tasks/ reaches the checks whose tasks, or the code those
  # tasks call, are in it (Impact::TASK_FILES, held to that by
  # TestGateAffected), and each of those runs whole, by the task the
  # default task names.
  def test_a_task_file_runs_the_checks_it_reaches_whole
    result = impact("tasks/doc_placement.rb")

    refute_predicate result, :full?
    assert_equal Impact::WHOLE.dup.insert(Impact::WHOLE.index("reuse:lint"), "docs:placement", "docs:visibility", "docs:pages"), result.tasks
    assert_equal %w[test:tooling], result.test_tasks
  end

  def test_a_task_file_and_a_gem_run_the_gem_s_checks_and_the_file_s_checks_for_every_gem
    tasks = impact("tasks/rbs_parity.rb", "gems/url/lib/ferro/url.rb").tasks

    assert_includes tasks, "compile:strict:url"
    refute_includes tasks, "compile:strict:idna"
    assert_includes tasks, "lint:rbs"
    assert_empty tasks.grep(/\Arbs:parity:/)
  end

  # The release tooling runs in no check of the gate's, so a change to it
  # runs the tooling's tests and the checks every push runs.
  def test_a_task_file_no_check_runs_runs_only_the_repository_s_checks
    %w[tasks/changelog.rb tasks/release.rb tasks/releases.rake tasks/version_files.rb].each do |path|
      assert_equal Impact::WHOLE, impact(path).tasks, path
    end
  end

  # RuboCop over every file, since a change to how RuboCop runs can change
  # any file's verdict.
  def test_a_task_file_that_reaches_rubocop_has_it_inspect_every_file
    result = impact("tasks/lint.rake")

    assert result.whole?("rubocop")
    refute impact("tasks/release.rb").whole?("rubocop")
    assert impact("tasks/gate.rake").whole?("rubocop")
  end

  # Every task file Impact::TASK_FILES lists is one the repository has.
  def test_every_task_file_listed_exists
    root = File.expand_path("../..", __dir__)

    Impact::TASK_FILES.each_key { |path| assert_path_exists File.join(root, path) }
  end

  # An exception file at the root reaches the checks that load it, for
  # every gem; the Clippy-allow check runs on every push already.
  def test_an_exception_file_runs_the_checks_that_load_it_for_every_gem
    result = impact("rbs_exceptions.rb")

    refute_predicate result, :full?, result.reason
    assert_includes result.tasks, "lint:rbs"
    assert_empty result.tasks.grep(/\Acompile:strict/)
    assert_equal Impact::WHOLE, impact("clippy_exceptions.rb").tasks
  end

  # git's ignore rules at the root are read by the checks that ask git
  # which files are untracked, for every gem, and by none of the others.
  def test_the_ignore_rules_run_the_checks_that_read_them_for_every_gem
    result = impact(".gitignore")

    refute_predicate result, :full?, result.reason
    assert_equal [*Impact::WHOLE, "package:check"].sort, result.tasks.sort
  end

  def test_every_exception_file_listed_exists
    root = File.expand_path("../..", __dir__)

    Impact::EXCEPTION_FILES.each_key { |path| assert_path_exists File.join(root, path) }
  end

  # The code that chooses what the gate and CI check, and no check runs,
  # is held to its rules by the tooling's tests, which every push runs. A
  # full run would prove nothing more, since the pushed code chooses what
  # its own push runs.
  def test_the_code_that_chooses_the_checks_runs_only_the_repository_s_checks
    %w[tasks/impact.rb tasks/checked_runs.rb tasks/gate_part.rb tasks/macos_checks.rb].each do |path|
      result = impact(path)

      refute_predicate result, :full?, path
      assert_empty result.gems, path
      assert_empty result.tasks - Impact::WHOLE - %w[rubocop], path
    end
  end

  def test_a_task_file_not_listed_runs_every_check
    %w[tasks/ferro_gems.rb tasks/beside.rb tasks/gate.rake tasks/setup.rb tasks/linux_env.rb tasks/new.rb].each do |path|
      result = impact(path)

      assert_predicate result, :full?, path
      assert_includes result.reason, path
    end
  end

  # Gemfile.lock: what a push changes in it, gem by gem.
  def test_a_lockfile_with_no_texts_to_compare_runs_every_check
    result = impact("Gemfile.lock")

    assert_predicate result, :full?
    assert_includes result.reason, "Gemfile.lock"
  end

  # A release of one of the repository's gems changes its version in its
  # folder and in Gemfile.lock.
  def test_a_locked_version_of_a_gem_here_runs_that_gem_s_checks
    result = locked("ferro-url (0.4.0)\n      rb_sys", "ferro-url (0.5.0)\n      rb_sys", "  ferro-url (0.4.0)\n", "  ferro-url (0.5.0)\n")

    refute_predicate result, :full?, result.reason
    assert_equal %w[url], result.gems.map(&:short_name)
    assert_includes result.tasks, "compile:strict:url"
  end

  def test_a_locked_tool_runs_the_checks_that_run_it_for_every_gem
    rubocop = locked("rubocop (1.84.2)", "rubocop (1.85.0)", "rubocop (1.84.2) sha256=11", "rubocop (1.85.0) sha256=33")

    refute_predicate rubocop, :full?, rubocop.reason
    assert rubocop.whole?("rubocop")
    assert_empty rubocop.gems
    assert_equal Impact::WHOLE.map { |name| (name == "rubocop:changed") ? "rubocop" : name }, rubocop.tasks

    steep = locked("steep (2.1.0)\n", "steep (2.1.1)\n")

    refute_predicate steep, :full?, steep.reason
    assert_includes steep.tasks, "steep"
    assert_empty steep.tasks.grep(/\Asteep:(?!no_untyped)/)
    refute_includes steep.tasks, "compile:strict:url"
    refute steep.whole?("rubocop")
  end

  def test_the_hook_runs_steep_for_every_gem_where_steep_runs_whole_and_for_the_selected_gems_otherwise
    assert_equal GEMS, impact("tasks/gate.rake").steep_gems
    assert_equal GEMS, locked("steep (2.1.0)\n", "steep (2.1.1)\n").steep_gems
    assert_equal %w[url], impact("gems/url/lib/ferro/url.rb").steep_gems.map(&:short_name)
    assert_empty impact("README.md").steep_gems
  end

  # parser is a dependency of RuboCop's and of Steep's, and of nothing else.
  def test_a_gem_two_tools_load_runs_the_checks_of_both
    result = locked("parser (3.3.12.0)", "parser (3.3.13.0)")

    assert result.whole?("rubocop")
    assert_includes result.tasks, "steep"
  end

  def test_a_locked_gem_impact_does_not_list_runs_every_check
    result = locked("prism (1.9.0)", "prism (1.9.1)")

    assert_predicate result, :full?
    assert_includes result.reason, "prism"
  end

  def test_a_lockfile_change_outside_its_gems_runs_every_check
    {
      "a platform" => ["  arm64-darwin\n  ruby", "  arm64-darwin\n  x86_64-linux\n  ruby"],
      "a requirement" => ["  rubocop (~> 1.84.0)", "  rubocop (~> 1.85.0)"],
      "Bundler's version" => ["4.0.0", "4.0.1"],
      "a source" => ["remote: gems/url", "remote: gems/urls"],
    }.each do |what, (from, to)|
      assert_predicate locked(from, to), :full?, what
    end
  end

  # A gem added to the lock reaches what the tools that need it reach only
  # once Impact lists it; until then, every check.
  def test_a_gem_added_to_the_lock_that_impact_does_not_list_runs_every_check
    result = locked("      parser (>= 3.3.0.2)\n", "      parser (>= 3.3.0.2)\n      newdep (~> 1.0)\n",
      "    prism (1.9.0)\n", "    newdep (1.0.0)\n    prism (1.9.0)\n")

    assert_predicate result, :full?
    assert_includes result.reason, "newdep"
  end

  # A gem added to the repository adds its block to PATH, its line to
  # DEPENDENCIES, and its line to CHECKSUMS, all of them its own.
  def test_a_gem_added_to_the_lock_runs_that_gem_s_checks
    result = locked(
      "PATH\n  remote: gems/idna\n", "PATH\n  remote: gems/arboard\n  specs:\n    ferro-arboard (0.1.0)\n\nPATH\n  remote: gems/idna\n",
      "  ferro-idna!\n", "  ferro-arboard!\n  ferro-idna!\n",
      "  ferro-idna (0.2.1)\n  ferro-url", "  ferro-arboard (0.1.0)\n  ferro-idna (0.2.1)\n  ferro-url"
    )

    refute_predicate result, :full?, result.reason
    assert_equal %w[arboard], result.gems.map(&:short_name)
  end

  # Gemfile's line for a gem's gemspec is that gem's; any other line is
  # every gem's.
  def test_a_gemfile_line_for_a_gem_s_gemspec_runs_that_gem_s_checks
    before = %(source "https://rubygems.org"\n\ngemspec path: "gems/url"\ngemspec path: "gems/idna"\n\ngem "rake"\n)
    added = before.sub(%(gemspec path: "gems/idna"\n), %(gemspec path: "gems/idna"\ngemspec path: "gems/arboard"\n))
    gemfile = -> (after) { impact("Gemfile", texts: { "Gemfile" => [before, after] }) }

    refute_predicate gemfile.call(added), :full?, gemfile.call(added).reason
    assert_equal %w[arboard], gemfile.call(added).gems.map(&:short_name)
    assert_predicate gemfile.call(before.sub(%(gem "rake"), %(gem "rake", "~> 13.0"))), :full?
    assert_equal %w[url], gemfile.call(before.sub(%(gemspec path: "gems/url"\n), "")).gems.map(&:short_name)
    assert_includes gemfile.call(added.sub("gems/arboard", "gems/gone")).reason, "gems/gone"
    assert_predicate impact("Gemfile", texts: { "Gemfile" => [nil, added] }), :full?
  end

  # A FerroGem in FERRO_GEMS is its gem's; the rest of tasks/ferro_gems.rb
  # is every gem's.
  def test_a_gem_s_entry_in_the_list_of_gems_runs_that_gem_s_checks
    entry = -> (name, needs = "[]") { %(  FerroGem.new(\n    short_name: "#{name}",\n    needs: #{needs},\n    smoke: <<~RUBY),\n      puts "#{name}"\n    RUBY\n) }
    list = -> (*entries, rest: "") { %(class FerroGem; end\n#{rest}\nFERRO_GEMS = [\n#{entries.join}].freeze\n) }
    before = list.call(entry.call("url"), entry.call("idna"))
    changed = lambda do |after, gems = GEMS|
      Impact.new(paths: ["tasks/ferro_gems.rb"], gems:, texts: { "tasks/ferro_gems.rb" => [before, after] })
    end

    added = changed.call(list.call(entry.call("url"), entry.call("arboard"), entry.call("idna")))
    refute_predicate added, :full?, added.reason
    assert_equal %w[arboard], added.gems.map(&:short_name)
    smoke = changed.call(list.call(entry.call("url").sub(%(puts "url"), %(puts "the url")), entry.call("idna")), PATTERN_GEMS)
    assert_equal %w[url urlpattern], smoke.gems.map(&:short_name)
    assert_predicate changed.call(list.call(entry.call("url"), entry.call("idna"), rest: "# a comment")), :full?
    assert_predicate changed.call(list.call(entry.call("idna"), entry.call("url"))), :full?
    assert_predicate changed.call(list.call(entry.call("url"))), :full?
    assert_predicate changed.call(list.call(entry.call("url"), entry.call("arboard").sub(%("arboard"), "NAME"), entry.call("idna"))), :full?
    apart = %(FERRO_GEMS = [\n  FerroGem.new(short_name: "url"),\n  FerroGem.new(short_name: "idna"),\n].freeze\n)
    together = %(FERRO_GEMS = [\n  FerroGem.new(short_name: "url"), FerroGem.new(short_name: "idna", needs: %w[url]),\n].freeze\n)
    assert_includes Impact::GemList.new(together).names, nil
    assert_predicate Impact.new(paths: ["tasks/ferro_gems.rb"], gems: GEMS, texts: { "tasks/ferro_gems.rb" => [apart, together] }), :full?
  end

  # A job of ci.yml that runs none of the gate's checks (Impact::CI_JOBS)
  # reaches only the CI work it does; any other job, and the rest of the
  # file, is what every check runs on in CI. The hook's gate reads none of
  # them, so there they run only the checks every push runs, and CI every
  # check (Impact#ci_reason).
  def test_a_change_to_a_ci_job_reaches_the_work_that_job_does
    jobs = %w[gate choose_gems options precompiled release].to_h { |name| [name, { "runs-on" => "ubuntu", "steps" => [{ "run" => name }] }] }
    workflow = -> (changes = {}, on = "push") { YAML.dump("name" => "CI", "on" => on, "jobs" => jobs.merge(changes)) }
    before = workflow.call
    changed = -> (after) { impact(".github/workflows/ci.yml", texts: { ".github/workflows/ci.yml" => [before, after] }) }
    edited = -> (name) { changed.call(workflow.call({ name => { "runs-on" => "ubuntu", "steps" => [{ "run" => "#{name} again" }] } })) }

    edited.call("release").then do |result|
      refute_predicate result, :full?, result.reason
      assert_equal Impact::WHOLE, result.tasks
      assert_empty result.option_set_gems
      assert_empty result.precompiled_gems
    end
    assert_equal GEMS, edited.call("options").option_set_gems
    assert_empty edited.call("options").precompiled_gems
    assert_equal GEMS, edited.call("precompiled").precompiled_gems
    assert_empty edited.call("precompiled").option_set_gems
    assert_equal Impact::WHOLE, changed.call("# a comment\n#{before}").tasks
    assert_nil edited.call("release").ci_reason
    { "gate" => "gate", "choose_gems" => "choose_gems", "new" => "new" }.merge("beyond its jobs" => nil).each do |says, name|
      result = name ? edited.call(name) : changed.call(workflow.call({}, "pull_request"))

      refute_predicate result, :full?, result.reason
      assert_equal Impact::WHOLE, result.tasks
      assert_includes result.ci_reason, says
      assert_includes result.description, "CI runs every check, since #{result.ci_reason}"
    end
    assert_predicate changed.call("jobs: ["), :full?
    assert_predicate impact(".github/workflows/ci.yml", texts: { ".github/workflows/ci.yml" => [nil, before] }), :full?
  end

  # The hook's gate runs no task of Impact::CI_TASK_FILES, so there they
  # run only the checks every push runs, and CI every check
  # (Impact#ci_reason).
  def test_a_change_to_the_tasks_only_ci_runs_reaches_every_check_in_ci_alone
    refute_empty Impact::CI_TASK_FILES
    Impact::CI_TASK_FILES.each do |path|
      result = impact(path)

      refute_predicate result, :full?, result.reason
      assert_equal Impact::WHOLE, result.tasks
      assert_includes result.ci_reason, path
      assert_predicate result.in_ci, :full?
    end
  end

  # On Linux the hook brings the packages one step of ci.yml installs
  # (LinuxEnv), so a change to that step reaches every check.
  def test_a_change_to_the_step_that_names_the_linux_packages_runs_every_check
    workflow = lambda do |packages, name = Impact::Workflow::HOOK_STEP|
      step = { "name" => name, "run" => "sudo apt-get install -y #{packages}" }
      YAML.dump("on" => "push", "jobs" => { "gate" => { "runs-on" => "ubuntu", "steps" => [step] } })
    end
    changed = -> (after) { impact(".github/workflows/ci.yml", texts: { ".github/workflows/ci.yml" => [workflow.call("xvfb"), after] }) }

    [workflow.call("xvfb dunst"), workflow.call("xvfb", "Install the packages")].each do |after|
      result = changed.call(after)

      assert_predicate result, :full?
      assert_includes result.reason, Impact::Workflow::HOOK_STEP
    end
    assert_includes changed.call(workflow.call("xvfb").sub("ubuntu", "ubuntu-24.04")).ci_reason, "gate"
  end

  # The scripts in .github/scripts/ run only in CI's jobs.
  def test_a_script_only_ci_runs_runs_every_check_in_ci_alone
    result = impact(".github/scripts/manylinux-gem.sh")

    refute_predicate result, :full?, result.reason
    assert_equal Impact::WHOLE, result.tasks
    assert_includes result.ci_reason, ".github/scripts/manylinux-gem.sh"
    assert_predicate impact(".github/other/manylinux-gem.sh"), :full?
  end

  def test_a_lockfile_with_no_change_runs_only_the_repository_s_checks
    assert_equal Impact::WHOLE, impact("Gemfile.lock", lockfiles: [LOCK, LOCK]).tasks
  end

  def test_a_lockfile_one_side_lacks_runs_every_check
    assert_predicate impact("Gemfile.lock", lockfiles: [nil, LOCK]), :full?
    assert_predicate impact("Gemfile.lock", lockfiles: [LOCK, nil]), :full?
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
      docs:pages:url
      docs:pages:idna
      reuse:lint
      rust:url
      rust:idna
      rust:no_allows
      pins:check
      package:check:url
      package:check:idna
    ], tasks
  end

  # The checks that read only what git tracks run in a rake of their own,
  # beside the rest, and the two run every task of the selection once
  # between them.
  def test_the_static_checks_of_a_selection_run_beside_the_rest
    result = impact("gems/url/lib/ferro/url.rb")

    assert_equal %w[rubocop:changed steep:url steep:no_untyped rdoc:check docs:placement:url pins:check], result.static_tasks
    assert_equal result.tasks - result.static_tasks, result.other_tasks
  end

  def test_a_full_impact_runs_the_static_checks_beside_the_rest_of_the_gate
    result = impact("tasks/gate.rake")

    assert_equal Impact::STATIC, result.static_tasks
    assert_equal Impact::CHECKS.keys - Impact::STATIC, result.other_tasks
  end

  def test_each_static_check_is_one_of_the_gate_s_in_its_order
    assert_equal Impact::CHECKS.keys & Impact::STATIC, Impact::STATIC
  end

  # Every task a check names, for each of +gems+: what the whole gate
  # runs, which a full impact stands for with the default task.
  private def every_task(gems)
    Impact::CHECKS.values.flatten.flat_map { |name| name.include?("%s") ? gems.map { |gem| format(name, gem.short_name) } : [name] }.uniq
  end

  # Two parts of the gate between them run every task a selection runs,
  # and no task twice: the repository's checks in the part that takes
  # them, each gem's in the part that takes the gem, and the tooling's
  # tests in both, each part its shard.
  def test_the_parts_of_a_selection_run_its_tasks_once_between_them
    result = impact("gems/url/lib/ferro/url.rb", "gems/idna/README.rdoc")
    first = result.tasks_for(GEMS.first(1), repository: true)
    second = result.tasks_for(GEMS.drop(1), repository: false)

    assert_equal (result.tasks + Impact::SHARDED).sort, (first + second).sort
    assert_equal %w[compile:strict:url test:tooling test:url], first.grep(/compile:strict|test:/)
    assert_equal %w[compile:strict:idna test:tooling test:idna], second.grep(/compile:strict|test:/)
    assert_equal Impact::SHARDED, second & Impact::WHOLE
  end

  # A check that runs whole for every gem is cut to the gems of the part,
  # and a full impact stands for every check.
  def test_the_parts_of_a_whole_check_and_of_a_full_impact_cover_every_gem_once
    whole_tests = impact("tasks/test.rake")
    full = impact("tasks/gate.rake")

    [[whole_tests, %w[test:url test:idna test:arboard]], [full, every_task(GEMS)]].each do |result, expected|
      tasks = result.tasks_for(GEMS.first(2), repository: true) + result.tasks_for(GEMS.drop(2), repository: false)
      unsharded = tasks - Impact::SHARDED

      assert_equal unsharded.uniq, unsharded
      assert_empty expected - tasks
    end
    assert_equal %w[test:tooling test:arboard], whole_tests.tasks_for(GEMS.drop(2), repository: false).grep(/test/)
    assert_equal (every_task(GEMS) + Impact::SHARDED).sort,
      (full.tasks_for(GEMS.first(2), repository: true) + full.tasks_for(GEMS.drop(2), repository: false)).sort
  end

  def test_a_part_with_no_gem_selected_runs_only_what_its_repository_flag_gives_and_its_shard
    result = impact("gems/url/lib/ferro/url.rb")

    assert_equal Impact::SHARDED, result.tasks_for(GEMS.drop(1), repository: false)
    assert_equal Impact::WHOLE.sort, result.tasks_for([], repository: true).sort
  end

  def test_the_tests_alone_run_the_tooling_s_and_each_selected_gem_s
    assert_equal %w[test:tooling test:url], impact("gems/url/lib/ferro/url.rb").test_tasks
    assert_equal %w[test:tooling], impact("README.md").test_tasks
  end

  # The gems whose extensions the strict compile builds, which the gate
  # then takes as compiled, and the gems whose tests run, each gem's
  # beside the others': the selected gems, or every gem where the check
  # runs whole.
  def test_the_compile_and_the_tests_cover_the_selected_gems_or_every_gem_when_whole
    url = impact("gems/url/lib/ferro/url.rb")

    assert_equal %w[url], url.compiled_gems.map(&:short_name)
    assert_equal %w[url], url.tested_gems.map(&:short_name)
    assert_equal GEMS, impact("tasks/gate.rake").compiled_gems
    assert_equal GEMS, impact("tasks/gate.rake").tested_gems
    assert_empty impact("tasks/test.rake").compiled_gems
    assert_equal GEMS, impact("tasks/test.rake").tested_gems
    assert_equal GEMS, impact("tasks/compile.rake").compiled_gems
    assert_empty impact("README.md").tested_gems
  end

  # A push that renames a gem changes its folder and tasks/ferro_gems.rb,
  # which runs every check, and the gem's option sets are still checked.
  def test_the_changed_gems_are_those_whose_folders_change_whether_or_not_every_check_runs
    renamed = impact("gems/url/lib/ferro/url.rb", "tasks/ferro_gems.rb", "gems/arboard/README.rdoc")

    assert_predicate renamed, :full?
    assert_equal %w[url arboard], renamed.changed_gems.map(&:short_name)
    assert_equal %w[url], impact("gems/url/lib/ferro/url.rb", "docs/x.md").changed_gems.map(&:short_name)
    assert_empty impact("Gemfile.lock", lockfiles: [LOCK, LOCK]).changed_gems
    assert_empty impact("tasks/test.rake").changed_gems
  end

  # But the tasks of Impact::TOGETHER, which run only when what they read
  # changed.
  def test_the_whole_repository_s_checks_are_every_check_that_names_no_gem
    assert_equal Impact::CHECKS.values.flatten.uniq.grep_v(/%s/) - Impact::TOGETHER, Impact::WHOLE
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

  # A configuration changes the verdict on files below its folder, which the
  # push need not touch, so RuboCop inspects the folder of a changed or
  # deleted one. A push that deletes the folder too leaves nothing for it to
  # apply to, and RuboCop fails on a path that does not exist.
  def test_rubocop_inspects_the_folder_of_a_changed_configuration
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(File.join(dir, "gems/url/lib"))
      FileUtils.mkdir_p(File.join(dir, "docs"))
      File.write(File.join(dir, "gems/url/.rubocop.yml"), "")
      File.write(File.join(dir, "gems/url/lib/kept.rb"), "")
      result = impact("gems/url/.rubocop.yml", "gems/url/lib/kept.rb", "docs/.rubocop.yml", "gems/idna/.rubocop.yml")

      assert_equal %w[--force-exclusion --only-recognized-file-types gems/url gems/url/lib/kept.rb docs], result.rubocop_arguments(dir)
    end
  end

  def test_a_selection_says_which_gems_it_checks_and_why
    assert_includes impact("gems/url/a.rb", "gems/idna/b.rb").description, "url and idna"
    assert_includes impact("README.md").description, "no gem"
    assert_includes impact("tasks/doc_placement.rb").description, "docs:placement and docs:visibility and docs:pages for every gem"
    assert_includes impact("tasks/gate.rake").description, "every check, since tasks/gate.rake"
  end

  # A CI run on trunk records the gems it ran every check for, and only
  # those: a check run for every gem is not every check of each.
  def test_the_checked_gems_are_the_selected_ones_or_every_gem_when_every_check_runs
    assert_equal %w[url], impact("gems/url/lib/ferro/url.rb", "tasks/test.rake").checked_gems.map(&:short_name)
    assert_equal GEMS, impact("tasks/gate.rake").checked_gems
    assert_empty impact("README.md").checked_gems
  end

  # An option set's check runs its gem's tests and signature checks, so
  # CI checks every gem's sets when one of those runs for every gem.
  def test_ci_checks_the_option_sets_of_the_selected_gems_or_every_gem_s_when_a_set_s_check_runs_whole
    assert_equal %w[url], impact("gems/url/lib/ferro/url.rb").option_set_gems.map(&:short_name)
    assert_equal GEMS, impact("tasks/test.rake").option_set_gems
    assert_equal GEMS, impact("tasks/rbs.rake").option_set_gems
    assert_empty impact("tasks/doc_pages.rb").option_set_gems
    assert_equal GEMS, impact("tasks/gate.rake").option_set_gems
  end

  def test_every_task_an_option_set_s_check_runs_is_one_of_the_option_set_checks
    templates = Impact::CHECKS.values_at(*Impact::OPTION_SET_CHECKS).flatten
    [*OptionSetCheck::CORE, OptionSetCheck::DESKTOP].each do |task|
      assert templates.any? { |template| task == template || task.start_with?(template.delete_suffix("%s")) }, task
    end
  end

  # No check of the gate's builds a precompiled gem, so a change to what
  # only those builds load builds every gem's in CI, and runs no check.
  def test_ci_builds_the_precompiled_gems_of_the_selected_gems_or_every_gem_s_when_their_build_changes
    assert_equal %w[url], impact("gems/url/lib/ferro/url.rb").precompiled_gems.map(&:short_name)
    assert_equal GEMS, impact("tasks/platform_gem.rb").precompiled_gems
    assert_empty impact("tasks/platform_gem.rb").checked_gems
    assert_empty impact("tasks/test.rake").precompiled_gems
    assert_equal GEMS, impact("tasks/gate.rake").precompiled_gems
  end

  # PRECOMPILED holds each file TASK_FILES lists that tasks/precompiled.rake
  # requires, itself or through another file of tasks/.
  def test_the_precompiled_files_are_those_the_precompiled_tasks_load_that_task_files_lists
    root = File.expand_path("../..", __dir__)
    loaded = []
    queue = ["tasks/precompiled.rake"]
    until queue.empty?
      path = queue.shift
      next if loaded.include?(path)

      loaded << path
      File.read(File.join(root, path)).scan(/^\s*require_relative "([^"]+)"/) do |(name)|
        queue << File.join(File.dirname(path), name.end_with?(".rb") ? name : "#{name}.rb")
      end
    end

    assert_equal (loaded & Impact::TASK_FILES.keys).sort, Impact::PRECOMPILED.sort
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

    # Gemfile.lock is read at the base and at the head, so a release's lock
    # line counts for the gem it releases.
    def test_it_compares_gemfile_lock_at_the_base_and_the_head
      base = commit("Gemfile.lock" => LOCK)
      commit("Gemfile.lock" => LOCK.sub("ferro-idna (0.2.1)\n      rb_sys", "ferro-idna (0.3.0)\n      rb_sys"))

      result = between(base)

      refute_predicate result, :full?, result.reason
      assert_equal %w[idna], result.gems.map(&:short_name)
    end

    # A push that adds a gem changes Gemfile and tasks/ferro_gems.rb beside
    # the gem's folder, and checks that gem alone.
    def test_it_compares_the_gemfile_and_the_list_of_gems_at_the_base_and_the_head
      list = -> (*names) { "FERRO_GEMS = [\n#{names.map { |name| %(  FerroGem.new(short_name: "#{name}"),\n) }.join}].freeze\n" }
      base = commit("Gemfile" => %(gemspec path: "gems/url"\n), "tasks/ferro_gems.rb" => list.call("url"))
      commit("Gemfile" => %(gemspec path: "gems/url"\ngemspec path: "gems/arboard"\n), "tasks/ferro_gems.rb" => list.call("url", "arboard"),
        "gems/arboard/lib/ferro/arboard.rb" => "one")

      result = between(base)

      refute_predicate result, :full?, result.reason
      assert_equal %w[arboard], result.gems.map(&:short_name)
    end

    def test_a_gemfile_lock_the_base_lacks_runs_every_check
      commit("Gemfile.lock" => LOCK)

      assert_predicate between(@base), :full?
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

    # CI's run on trunk diffs each gem from its own base, so a gem checked
    # since another gem changed is not checked for that change again.
    def test_since_each_gem_s_base_selects_the_gems_changed_since_their_own
      second = commit("gems/url/lib/a.rb" => "two")
      commit("gems/idna/lib/b.rb" => "two")

      result = Impact.since({ "url" => second, "idna" => @base, "arboard" => @base }, gems: GEMS, chdir: @repo)

      refute_predicate result, :full?
      assert_equal %w[idna], result.gems.map(&:short_name)
      assert_empty result.option_set_gems - result.gems
    end

    # A change every check reads checks each gem whose base is older than
    # it, RuboCop on every file with them, and every check only when no
    # gem's base is newer.
    def test_since_a_shared_change_checks_each_gem_whose_base_is_older
      commit("Rakefile" => "changed")
      third = git("rev-parse", "HEAD")

      result = Impact.since({ "url" => @base, "idna" => third, "arboard" => @base }, gems: GEMS, chdir: @repo)

      refute_predicate result, :full?
      assert_equal %w[url arboard], result.gems.map(&:short_name)
      assert result.whole?("rubocop")
      assert_includes result.tasks, "rubocop"
      refute_includes result.tasks, "test:idna"
      assert_predicate Impact.since({ "url" => @base, "idna" => @base, "arboard" => @base }, gems: GEMS, chdir: @repo), :full?
    end

    # A check a change runs for every gem runs for every gem, whichever
    # gem's diff holds it.
    def test_since_a_check_one_diff_runs_whole_runs_for_every_gem
      commit("tasks/test.rake" => "changed")
      second = git("rev-parse", "HEAD")

      result = Impact.since({ "url" => @base, "idna" => second, "arboard" => second }, gems: GEMS, chdir: @repo)

      assert_empty result.gems
      assert result.whole?("test")
      assert_equal GEMS, result.tested_gems
    end

    def test_since_a_change_to_the_precompiled_builds_in_one_diff_builds_every_gem_s
      commit("tasks/platform_gem.rb" => "changed")
      second = git("rev-parse", "HEAD")

      result = Impact.since({ "url" => @base, "idna" => second, "arboard" => second }, gems: GEMS, chdir: @repo)

      assert_empty result.gems
      assert_equal GEMS, result.precompiled_gems
    end

    # A change to what only CI runs runs every check in CI, where the
    # push's diff runs only those every push runs.
    def test_since_a_change_only_ci_runs_checks_every_gem
      workflow = -> (run) { YAML.dump("on" => "push", "jobs" => { "gate" => { "runs-on" => "ubuntu", "steps" => [{ "run" => run }] } }) }
      base = commit(".github/workflows/ci.yml" => workflow.call("one"))
      second = commit(".github/workflows/ci.yml" => workflow.call("two"))
      commit("gems/url/lib/a.rb" => "two")

      refute_predicate between(base), :full?
      result = Impact.since({ "url" => base, "idna" => base, "arboard" => second }, gems: GEMS, chdir: @repo)

      refute_predicate result, :full?
      assert_equal %w[url idna], result.gems.map(&:short_name)
      assert result.whole?("rubocop")
      full = Impact.since({ "url" => base, "idna" => base, "arboard" => base }, gems: GEMS, chdir: @repo)

      assert_predicate full, :full?
      assert_includes full.reason, "gate"
    end

    def test_since_a_gem_with_no_base_gets_every_check
      result = Impact.since({ "url" => @base }, gems: GEMS, chdir: @repo)

      assert_equal %w[idna arboard], result.gems.map(&:short_name)
      assert_predicate Impact.since({}, gems: GEMS, chdir: @repo), :full?
    end

    # A gate task takes one argument: a commit, each gem's base, or none.
    def test_for_reads_a_commit_each_gem_s_base_or_nothing
      second = commit("gems/url/lib/a.rb" => "two")
      argument = Impact.bases_argument({ "url" => second, "idna" => @base, "arboard" => @base })

      assert_equal "url=#{second} idna=#{@base} arboard=#{@base}", argument
      refute_includes argument, ","
      assert_empty Impact.for(argument, gems: GEMS, chdir: @repo).gems
      assert_equal %w[url], Impact.for(@base, gems: GEMS, chdir: @repo).gems.map(&:short_name)
      [nil, "", " "].each { |blank| assert_predicate Impact.for(blank, gems: GEMS, chdir: @repo), :full? }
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
