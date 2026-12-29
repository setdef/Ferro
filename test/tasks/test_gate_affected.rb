# frozen_string_literal: true

require "test_helper"
require "bundler"
require "json"
require "open3"
require "prism"
require_relative "../../tasks/ferro_gems"
require_relative "../../tasks/gate_answers"
require_relative "../../tasks/impact"
require_relative "../../tasks/linux_env"

# Tests the tasks the pre-push hook runs (docs/contributors/design/gate.md, "What a push can affect") against the real
# Rakefile: that the gate is Impact::CHECKS, that every task a selection
# names exists for every gem, that a gem's selection reaches each of that
# gem's tasks the whole gate reaches, that gate:affected runs what Impact
# chooses, and that Impact's narrower rules for tasks/ and Gemfile.lock
# leave out no check a change there can reach.
# A script loads the Rakefile and answers every test's questions about it
# (test/tasks/gate_questions.rb), which rake runs before these tests start
# (tasks/gate_answers.rb).
class TestGateAffected < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)

  def self.answers
    @answers ||= GateAnswers.of(ROOT, GateAnswers::GATE)
  end

  private def answers
    self.class.answers
  end

  def test_the_gate_runs_the_desktop_tests_and_each_check_impact_knows
    assert_equal ["test:allow_desktop", *Impact::CHECKS.keys], answers.fetch("default")
  end

  def test_every_task_a_selection_names_exists_for_every_gem
    assert_empty answers.fetch("missing")
  end

  # A task of one gem's that the whole gate runs, and a selection of that
  # gem does not, is a check the pre-push gate would skip.
  def test_a_gem_s_selection_reaches_every_task_of_that_gem_the_whole_gate_reaches
    answers.fetch("unreached").each { |gem, tasks| assert_empty tasks, gem }
  end

  # rake gate:<name> is a contributor's run of what the pre-push gate runs
  # for that gem, so every task Impact::CHECKS names once for each gem
  # must be one it reaches. A check that reads the whole repository, with
  # no task for one gem, is not in it.
  def test_a_gem_s_own_gate_reaches_every_task_the_gate_names_for_each_gem
    each_gem = Impact::CHECKS.values.flatten.grep(/%s/).uniq

    answers.fetch("gate_reaches").each do |gem, reached|
      assert_empty each_gem.map { |name| format(name, gem) } - reached, "rake gate:#{gem} leaves these tasks out"
    end
  end

  # A check that reads the whole repository can have a task for one gem,
  # named for the whole one's with the gem's short name after it. rake
  # gate:<name> runs each such task, and the two checks that slipped past
  # it have one.
  def test_a_gem_s_own_gate_reaches_the_one_gem_form_of_each_whole_check_that_has_one
    answers.fetch("gate_reaches").each do |gem, reached|
      forms = answers.fetch("per_gem_forms").fetch(gem)

      assert_includes forms, "steep:no_untyped:#{gem}"
      assert_includes forms, "rdoc:check:#{gem}"
      assert_empty forms - reached, "rake gate:#{gem} leaves these tasks out"
    end
  end

  # The tooling's tests, and the checks that read only what git tracks
  # (lint:static), start in rakes of their own before the rest, and the
  # gate waits for them after it. The commit checked out changes nothing
  # since itself, so only the repository's checks run, and with no base
  # the hook runs those alone and leaves every gem's checks to CI
  # (docs/contributors/design/gate.md, "What the hook leaves to CI").
  def test_with_or_without_a_base_gate_affected_runs_the_repository_s_checks_after_allowing_the_desktop_tests
    ["gate:affected[HEAD]", "gate:affected[]"].each do |run|
      assert_equal %w[
        test:allow_desktop
        test:fast_tier
        test:tooling:beside
        lint:static:beside
        test:tooling
        reuse:lint
        rust:no_allows
        test:core:wait
        lint:static:wait
        test:tooling:wait
      ], answers.fetch(run), run
    end
    %w[lint:static[HEAD] lint:static[]].each do |run|
      assert_equal %w[rubocop:changed steep:no_untyped rdoc:check pins:check], answers.fetch(run), run
    end
    assert_equal Impact::WHOLE.sort, (answers.fetch("gate:affected[HEAD]") + answers.fetch("lint:static[HEAD]")).intersection(Impact::WHOLE).sort
  end

  # The tooling's shards run the tests' command, not a rake, which would
  # load the Rakefile and fetch every gem's crates again in each, and the
  # rake that starts them fetches the crates first, once. They start the
  # Ruby that Rake's FileUtils::RUBY names, which is the RUBY variable where
  # one is set. CI sets it for Ruby 4.1 on Windows with backslashes, where
  # RbConfig.ruby has forward slashes.
  def test_the_tooling_s_shards_run_the_test_command_after_one_fetch
    shards = answers.fetch("tooling_shards")

    assert_equal %w[test:cargo_metadata test:gate_answers test:library_builds], shards.fetch("prerequisites")
    assert_equal 1, shards.fetch("commands").size
    command = shards.fetch("commands").first.join(" ")
    assert command.start_with?(shards.fetch("ruby")), command
    assert_includes command, "test/tasks/test_gate_affected.rb"
    refute_match(/\srake\s/, command)
  end

  # What the tooling's tests read is saved before they start, however rake
  # starts them (tasks/cargo_metadata.rb, tasks/gate_answers.rb).
  def test_rake_saves_what_the_tooling_s_tests_read_before_they_start
    assert_equal %w[test:cargo_metadata test:gate_answers test:library_builds], answers.fetch("tooling_prerequisites")
    root, file = answers.fetch("saved_answers")

    assert File.identical?(root, ROOT), root
    assert_equal File.join(root, "tmp/gate-answers.json"), file
  end

  # Each gem's tests that leave the desktop alone run in a rake of their
  # own, which takes as compiled the gem's extension and those of the gems
  # it needs, since the rake that starts it compiled them. Two such rakes
  # that compiled a gem both need would each run its extconf.rb and make
  # in the one build folder, and one make found the Makefile the other's
  # extconf.rb was writing ("No targets").
  def test_each_gem_s_core_tests_run_in_a_rake_that_takes_its_extension_and_those_it_needs_as_compiled
    expected = answers.fetch("gems").to_h do |gem|
      [gem, [*answers.fetch("with_needed").fetch(gem).map { |each| "compile:assume:#{each}" }, "test:core:#{gem}"]]
    end

    assert_equal expected, answers.fetch("core_lanes")
  end

  # A gem's tests compile its crates, so the rakes share slots, and a push
  # that runs every gem's tests holds the memory of a few at a time.
  def test_the_core_tests_rakes_share_one_set_of_slots
    distinct, slots, expected = answers.fetch("core_slots")

    assert_equal 1, distinct
    assert_equal expected, slots
  end

  # A push that changes a gem's code leaves its option sets to CI.
  def test_a_gem_s_selection_leaves_its_option_sets_to_ci
    answers.fetch("one_gem").each do |gem, ran|
      assert_empty ran.grep(/\Aoptions:/), gem
      assert_includes ran, "test:core:#{gem}", gem
    end
  end

  # A push that changes a file only some of a gem's option sets build
  # checks those sets, each in a checkout of its own beside the other
  # checks, and then its desktop tests, after the gate's own
  # (docs/contributors/design/gate.md, "Option sets beside the gate").
  def test_a_change_to_a_file_only_some_option_sets_build_checks_those_sets
    ran = answers.fetch("set_file")
    sets = %w[v1 v1-fallback]

    assert_equal sets, ran.grep(/\Aoptions:kdl:.*:beside\z/).map { |name| name.delete_prefix("options:kdl:").delete_suffix(":beside") }
    assert_equal sets, ran.grep(/\Aoptions:kdl:.*:desktop\z/).map { |name| name.delete_prefix("options:kdl:").delete_suffix(":desktop") }
    assert_empty ran.grep(/\Aoptions:(?!kdl:|wait)/)
    assert_operator ran.index("options:kdl:v1:beside"), :<, ran.index { |name| name.start_with?("-S rake compile:") }, ran.inspect
    assert_operator ran.index("test:core:kdl"), :<, ran.index("options:kdl:v1:desktop"), ran.inspect
    assert_operator ran.index("options:kdl:v1-fallback:desktop"), :<, ran.index("options:wait"), ran.inspect
  end

  # CI's gate jobs run the whole gate, rake's default task, when no gem has
  # a base, and otherwise the selection's checks one after another, in the
  # gate's order, with the desktop allowed. The commit checked out changes
  # nothing since itself, so only the checks no gem owns run.
  def test_gate_since_runs_the_whole_gate_or_the_selection_s_checks_in_order
    assert_equal %w[test:allow_desktop default], answers.fetch("gate:since[]")
    assert_equal %w[
      test:allow_desktop
      test:tooling
      rubocop:changed
      steep:no_untyped
      rdoc:check
      reuse:lint
      rust:no_allows
      pins:check
    ], answers.fetch("gate:since[HEAD]")
  end

  # A gate job that takes the gate in parts runs, between its parts, each
  # check for each gem, and each of the repository's checks, once, and each
  # part a shard of the tooling's tests (docs/contributors/design/gate.md,
  # "Parts of the gate"). A part's compiles and its packaging checks each
  # run together, so they stand here for the tasks they run.
  def test_gate_since_parts_run_every_task_of_the_whole_gate_once_between_them
    parts = %w[0/2 1/2].map { |part| checks_of(answers.fetch("gate:since[,#{part}]")) }
    shards = parts.map { |ran| ran.grep(/\Atest:tooling\b/) }
    others = parts.map { |ran| ran.grep_v(/\Atest:tooling\b/) }

    refute_empty others.first
    refute_empty others.last
    assert_equal [["test:tooling@0/2"], ["test:tooling@1/2"]], shards
    assert_equal (answers.fetch("every_task") - ["test:tooling"]).sort, others.flatten.sort
    assert_empty others.last & Impact::WHOLE
    assert_equal (Impact::WHOLE - ["test:tooling"]).sort, others.first.intersection(Impact::WHOLE).sort
  end

  # The checks that +ran+, what a part of the gate ran, names: the strict
  # compile of each gem its one rake compiles, the packaging check of each
  # gem its other checks run for, and each other task, but those that make
  # way for a check.
  private def checks_of(ran)
    compiles, others = ran.partition { |name| name.start_with?("-S rake ") }
    packages, others = others.partition { |name| name.start_with?("package check ") }
    compiled = compiles.flat_map { |name| name.split.drop(2) }.map { |name| name.sub("compile:", "compile:strict:") }
    gems = others.grep(/\Atest:(?!tooling|allow)/).map { |name| name.delete_prefix("test:") }
    assert_equal 1, packages.size
    assert_empty gems - packages.first.split
    compiled + gems.map { |gem| "package:check:#{gem}" } +
      others.grep_v(/\A(?:test:allow_desktop|compile:|package:fetch|crates)/)
  end

  # A rake for each gem's compile, and the tests' rake after it, would each
  # run extconf.rb and make again for every gem that gem needs, and a
  # packaging check for each gem would build each of those gems' packages
  # again. So a part's time would grow with the gems its gems need.
  def test_a_part_compiles_each_gem_once_and_builds_each_package_once
    needs = answers.fetch("with_needed")
    %w[0/2 1/2].each do |part|
      ran = answers.fetch("gate:since[,#{part}]")
      compiled = ran.grep(/\A-S rake /).flat_map { |name| name.split.drop(2) }.map { |name| name.delete_prefix("compile:") }
      built = compiled.flat_map { |gem| needs.fetch(gem) }.uniq

      assert_equal 1, ran.grep(/\A-S rake /).size, part
      assert_equal built.sort, ran.grep(/\Acompile:assume:/).map { |name| name.delete_prefix("compile:assume:") }.sort, part
      assert_operator ran.rindex { |name| name.start_with?("compile:assume:") }, :<, ran.index("test:#{compiled.first}"), part
      assert_equal ["package check #{(answers.fetch('gems') & built).join(' ')}"], ran.grep(/\Apackage check /), part
      assert_equal ran.last, ran.grep(/\Apackage check /).first, part
    end
  end

  # CI's options jobs check the option sets of the gems what changed since
  # each gem's base can affect: every gem's, for this system, when no gem
  # has a base, and none when nothing changed since the commit checked out.
  def test_gate_option_sets_checks_the_sets_of_the_gems_the_bases_select
    platform = answers.fetch("platform")
    sets = answers.fetch("option_platforms").flat_map do |gem, offered|
      offered.select { |_, platforms| platforms.include?(platform) }.keys.map { |set| "#{gem}:#{set}" }
    end

    refute_empty sets
    assert_equal sets.sort, answers.fetch("option_sets[]").sort
    assert_empty answers.fetch("option_sets[HEAD]")
  end

  # Two jobs that take a system's sets between them check each set once.
  def test_gate_option_sets_parts_check_each_set_once
    whole = answers.fetch("option_sets[]")
    parts = %w[0/2 1/2].map { |part| answers.fetch("option_sets[,#{part}]") }

    refute_empty parts.first
    assert_equal whole.sort, parts.flatten.sort
  end

  # A push that changes one file in each of two gems runs Steep for the
  # first in the gate's order alone (HookChecks#gems), with the same command
  # as steep:<gem> but for the number of its workers, and no task runs one
  # a second time.
  def test_lint_static_runs_the_steep_of_the_gem_the_hook_checks
    gems, together, ran = answers.fetch("static_steeps")

    assert_equal [["bundle exec steep check --group #{gems.first} --jobs=2", { "FERRO_STEEP_GEM" => gems.first }]], together
    assert_empty ran.grep(/\Asteep:(?!no_untyped)/)
  end

  # With no base, or nothing changed in a gem, lint:static runs no gem's
  # Steep: CI runs those.
  def test_lint_static_runs_no_steep_for_a_push_that_changes_no_gem
    assert_empty answers.fetch("steeps of lint:static[]")
    assert_empty answers.fetch("steeps of lint:static[HEAD]")
  end

  # A set's checks are the gem's tests, test:<gem> as its parts, and its
  # signature checks, with the set's FERRO_OPTIONS. A set that keeps the
  # default build's signature files and Ruby leaves out RBS validation and
  # Steep, which would read what the gate's checks of the gem read.
  def test_each_option_set_s_check_runs_the_gem_s_tests_and_signature_checks_for_it
    checks = answers.fetch("option_checks")
    offered = answers.fetch("option_platforms").flat_map { |gem, sets| sets.keys.map { |set| "#{gem}:#{set}" } }

    assert_equal offered.sort, checks.keys.sort
    checks.each do |label, check|
      gem = label.split(":").first
      expected = [*answers.fetch("test_tasks").fetch(gem), "rbs:validate:#{gem}", "steep:#{gem}", "rbs:parity:#{gem}"]
      expected -= ["rbs:validate:#{gem}", "steep:#{gem}"] if check.fetch("default_files")

      assert_equal({ "FERRO_OPTIONS" => label }, check.fetch("env"), label)
      assert_equal expected.sort, check.fetch("tasks").sort, label
    end
  end

  # Once a rake takes a gem's extension as compiled, no compile there
  # configures, makes, or installs it again, which would write the
  # extension a test beside it may have loaded.
  # A gem's strict compile compiles the gems it needs as well, so
  # gate:affected takes each of them as compiled before it starts the gem's
  # tests, whose rake would otherwise run every needed gem's extconf.rb,
  # make, and make install again.
  def test_a_selection_takes_every_gem_its_strict_compile_built_as_compiled
    gem, ran = answers.fetch("needy_gem")
    needed = answers.fetch("with_needed").fetch(gem)
    tests = ran.index("test:core:#{gem}:beside")

    assert_operator needed.size, :>, 1
    assert ran.index("-S rake compile:#{gem}"), ran.inspect
    needed.each do |each|
      assumed = ran.index("compile:assume:#{each}")

      assert assumed, "gate:affected takes #{each}, which #{gem} needs, as compiled"
      assert_operator assumed, :<, tests
    end
  end

  # A rake for each gem's strict compile would run extconf.rb, make, and
  # make install again for every gem the earlier ones had compiled, so
  # one rake compiles every selected gem, and runs each compile once.
  def test_a_selection_s_gems_compile_strictly_in_one_rake
    changed, _, ran = answers.fetch("needed_gem")

    assert_equal ["-S rake #{changed.map { |gem| "compile:#{gem}" }.join(' ')}"], ran.grep(/\A-S rake /)
    assert_empty ran.grep(/\Acompile:strict/)
  end

  # Each gem's packaging check builds and checks the gems it needs too, so
  # one run for each selected gem would check a needed gem once for each.
  def test_a_selection_s_packages_and_those_they_need_are_checked_in_one_run
    gems, ran = answers.fetch("two_gemspecs")
    needed = gems.flat_map { |gem| answers.fetch("with_needed").fetch(gem) }

    assert_equal ["package check #{(answers.fetch('gems') & needed).join(' ')}"], ran.grep(/\Apackage check /)
    assert_empty ran.grep(/\Apackage:check/)
  end

  # The hook checks one gem a push changes, and leaves the others, the
  # gems that need it, and their packaging to CI.
  def test_a_selection_leaves_the_gems_that_need_a_changed_gem_to_ci
    changed, in_ci, ran = answers.fetch("needed_gem")
    tested = ran.grep(/\Atest:core:.*:beside\z/).map { |name| name.delete_prefix("test:core:").delete_suffix(":beside") }

    assert_operator (in_ci - changed).size, :>, 1
    assert_equal changed.sort, tested.sort
    assert_empty ran.grep(/\Apackage/)
  end

  def test_a_gem_taken_as_compiled_compiles_nothing_more
    assert_empty answers.fetch("assumed")
    refute_empty answers.fetch("unassumed")
  end

  # Each file in tasks/ Impact::TASK_FILES lists runs no check it does not
  # list: no task of an unlisted check is defined there, and no code such a
  # task runs is defined there, as far as names show (TaskFileReach).
  def test_each_task_file_lists_every_check_whose_code_it_holds
    reach = TaskFileReach.new(ROOT, answers.fetch("check_files"))

    Impact::TASK_FILES.each do |path, checks|
      assert_empty reach.checks(path) - checks, "#{path} holds code these checks run, which Impact::TASK_FILES leaves out"
    end
  end

  # Every file git tracks in tasks/ has a rule: Impact::TASK_FILES, which
  # the test before this holds to every check the file's code reaches,
  # Impact::SHARED_TASK_FILES, which runs every check, or
  # Impact::CI_TASK_FILES, which leaves it to CI. A file with none would run every check, and nobody would have chosen that.
  def test_every_task_file_has_a_rule
    files = Tracked.files(ROOT, "tasks/*")

    refute_empty files
    ruled = [*Impact::TASK_FILES.keys, *Impact::SHARED_TASK_FILES, *Impact::CI_TASK_FILES]
    assert_empty files - ruled, "these files in tasks/ have no rule in Impact"
    assert_equal ruled.uniq, ruled, "these files have two rules in Impact"
    assert_empty ruled - files, "Impact names these files, which git doesn't track"
  end

  # Impact compares Gemfile, Gemfile.lock, and tasks/ferro_gems.rb gem by
  # gem, so each has to show it every gem: a line or an entry it can't
  # give a gem would run every check, and one it gave the wrong gem would
  # leave that gem's checks out.
  def test_impact_finds_every_gem_in_each_file_it_compares
    lock = Impact::Lockfile.new(File.read(File.join(ROOT, "Gemfile.lock")))
    FERRO_GEMS.each do |gem|
      assert_includes lock.keys, ["PATH", gem.name], "Gemfile.lock's PATH section for #{gem.name}"
      assert_includes lock.keys, ["DEPENDENCIES", gem.name], "Gemfile.lock's DEPENDENCIES line for #{gem.name}"
    end
    refute(lock.keys.any? { |section, name| section == "PATH" && name.nil? }, "a PATH section in Gemfile.lock that takes no gem of FERRO_GEMS")
    assert_equal FERRO_GEMS.map(&:dir).sort, Impact::Gemfile.new(File.read(File.join(ROOT, "Gemfile"))).keys.compact.sort
    assert_equal FERRO_GEMS.map(&:short_name), Impact::GemList.new(File.read(File.join(ROOT, "tasks/ferro_gems.rb"))).names
  end

  # ferro-url's tests load ferro-idna's errors.rb and read its Cargo.lock.
  def test_a_change_to_a_file_another_gem_s_tests_read_checks_that_gem
    %w[gems/idna/lib/ferro/idna/errors.rb gems/idna/Cargo.lock].each do |path|
      assert_path_exists File.join(ROOT, path)
      assert_includes Impact.new(paths: [path], gems: FERRO_GEMS).gems.map(&:short_name), "url", path
    end
  end

  # Only rbs validate of every gem at once reads two unrelated gems'
  # signatures together, and it is what finds a method both declare.
  def test_a_gem_a_push_adds_has_its_signatures_validated_with_every_gem_s
    Dir.mktmpdir do |dir|
      clash = "module Ferro\n  module Clash\n    def self.x: () -> String\n  end\nend\n"
      sigs = %w[a b].map do |name|
        FileUtils.mkdir_p(File.join(dir, name))
        File.write(File.join(dir, name, "#{name}.rbs"), clash)
        File.join(dir, name)
      end
      validates = -> (folders) { Open3.capture2e("bundle", "exec", "rbs", *folders.flat_map { |each| ["-I", each] }, "validate").last.success? }

      sigs.each { |sig| assert validates.call([sig]), "#{sig} is valid alone" }
      refute validates.call(sigs), "the two are not valid together"
    end

    gemfile = File.read(File.join(ROOT, "Gemfile"))
    line = %(gemspec path: "gems/libc"\n)
    assert_includes gemfile, line
    added = Impact.new(paths: ["Gemfile", "gems/libc/sig/libc.rbs"], gems: FERRO_GEMS,
      texts: { "Gemfile" => [gemfile.sub(line, ""), gemfile] })

    refute_empty added.tasks & %w[default lint:rbs rbs:validate], added.tasks.join(" ")
  end

  # Each exception file at the root runs no check it does not list: no
  # task of an unlisted check loads it, apart from the tasks every push runs.
  def test_each_exception_file_lists_every_check_that_loads_it
    answers.fetch("exception_checks").each do |path, checks|
      assert_empty checks - Impact::EXCEPTION_FILES.fetch(path), "#{path} is loaded by these checks, which Impact::EXCEPTION_FILES leaves out"
    end
    assert_equal Impact::EXCEPTION_FILES.keys.sort, answers.fetch("exception_checks").keys.sort
    assert_includes answers.fetch("exception_checks").fetch("rbs_exceptions.rb"), "lint:rbs"
  end

  # A change to git's ignore rules reaches only the checks
  # Impact::IGNORE_FILES lists, beside those every push runs whole: every
  # file that asks git about untracked or ignored files is in tasks/, and
  # reaches no other check (TaskFileReach), so no gem's code, build, or
  # test asks.
  def test_only_the_checks_impact_lists_ask_git_about_ignored_files
    asks = /\bgit\b[^\n]*["'](?:--others|--ignored|--exclude-standard|check-ignore|status|clean)["']/
    askers = Tracked.files(ROOT, "**/*.rb", "**/*.rake", "**/*.gemspec", "Rakefile", "bin/*").reject { |path| path.start_with?("test/") }
      .select { |path| File.read(File.join(ROOT, path)).match?(asks) }
    reach = TaskFileReach.new(ROOT, answers.fetch("check_files"))
    whole = Impact::CHECKS.reject { |_, templates| templates.any? { |name| name.include?("%s") } }.keys

    refute_empty askers
    askers.each do |path|
      assert path.start_with?("tasks/"), "#{path} asks git about ignored files, and Impact::IGNORE_FILES lists no check for it"
      assert_empty reach.checks(path) - whole - Impact::IGNORE_FILES.fetch(".gitignore"),
        "#{path} asks git about ignored files for these checks, which Impact::IGNORE_FILES leaves out"
    end
  end

  # A change to a tooling test reaches only the checks every push runs
  # (Impact::REPOSITORY_ONLY): no test task but the tooling's runs a file
  # in its folder or puts the folder on its load path, and no Ruby file
  # outside it requires or loads one there. The tooling's tests that CI's
  # macOS job runs have a task of their own, which no check of the gate's
  # runs: that job runs it when a file they read or start from changes
  # (MacosChecks).
  def test_only_the_tooling_s_tests_load_a_file_in_their_folder
    assert_equal %w[tooling tooling:macos], answers.fetch("tooling_folder_tasks")
    assert_empty Loads.new(ROOT).into("test/"), "these files load a tooling test, which Impact::REPOSITORY_ONLY leaves out"
  end

  # A change to a gem's tests or documents (Impact::OWN_FILES) checks the
  # gem alone: no Ruby file outside the gem's folder loads a file in its
  # test/ or docs/, no other gem's Ruby names one of them, its README, or
  # its CHANGELOG as a path (Loads), no gem packages either folder, so no
  # other gem's packaging check builds them, and the gem's README and
  # CHANGELOG, which its package holds, are otherwise read only through that
  # package, which the gem's own packaging check builds as well.
  def test_only_a_gem_s_own_checks_read_its_tests_and_documents
    loads = Loads.new(ROOT)
    own = Impact::OWN_FILES.map(&:source)

    assert_equal ['\Adocs/', '\Atest/', '\AREADME\.rdoc\z', '\ACHANGELOG\.md\z'], own
    FERRO_GEMS.each do |gem|
      %w[test/ docs/ README.rdoc CHANGELOG.md].each do |file|
        readers = loads.into("#{gem.dir}/#{file}").reject { |path| path.start_with?("#{gem.dir}/") }

        assert_empty readers, "these files read #{gem.dir}/#{file}, which Impact::OWN_FILES holds to #{gem.name}'s checks"
      end
      %w[test docs].each do |folder|
        refute_includes gem.packaged, folder, "#{gem.name} packages #{folder}/, which Impact::OWN_FILES holds to its checks"
      end
      assert_includes gem.packaged, "README.rdoc", gem.name
      assert_includes gem.packaged, "CHANGELOG.md", gem.name
    end
  end

  # Loads finds another gem's document in each way a gem's test would name
  # it: whole in one string, or in the parts File.join takes.
  def test_a_gem_s_read_of_another_gem_s_document_is_found
    reads = [
      %(File.read(File.join(ROOT, "..", "a", "README.rdoc"))),
      %(File.read(File.expand_path("../../a/README.rdoc", __dir__))),
      %(Dir[File.join(ROOT, "../a/docs")]),
      %(File.read("gems/a/CHANGELOG.md")),
    ]
    reads.each do |read|
      Dir.mktmpdir do |dir|
        files = { "gems/a/README.rdoc" => "", "gems/a/CHANGELOG.md" => "", "gems/a/docs/x.md" => "", "gems/b/test/test_b.rb" => "#{read}\n" }
        files.each do |path, text|
          FileUtils.mkdir_p(File.dirname(File.join(dir, path)))
          File.write(File.join(dir, path), text)
        end
        [%w[init -q], %w[add -A]].each { |args| assert system("git", "-C", dir, *args) }

        found = %w[README.rdoc CHANGELOG.md docs/].flat_map { |own| Loads.new(dir).into("gems/a/#{own}") }

        assert_equal ["gems/b/test/test_b.rb"], found.uniq, read
      end
    end
  end

  # A change to a workflow Impact::REPOSITORY_ONLY lists reaches only the
  # checks every push runs: outside the paths on that list, only a task
  # file with an empty entry in Impact::TASK_FILES contains its name on a
  # line that is not a comment, so GitHub runs it apart from CI, and
  # neither the hook nor any check reads it.
  def test_each_workflow_only_the_repository_s_checks_read_is_named_by_no_check
    workflows = Tracked.files(ROOT, ".github/workflows/*").select { |path| repository_only?(path) }
    refute_empty workflows

    workflows.each do |workflow|
      named = Tracked.files(ROOT, "**").reject { |path| path == workflow || repository_only?(path) }.select do |path|
        full = File.join(ROOT, path)
        File.file?(full) && File.binread(full).each_line.any? { |line| !line.lstrip.start_with?("#") && line.include?(File.basename(workflow)) }
      end
      readers = named.reject { |path| Impact::TASK_FILES[path]&.empty? }

      assert_empty readers, "these files contain #{workflow}'s name outside a comment, though Impact::REPOSITORY_ONLY lists it"
    end
  end

  # A script in Impact::CI_SCRIPTS runs only in CI: outside .github/, no
  # file contains its name on a line that is not a comment, so the hook
  # and its checks never run it.
  def test_each_script_impact_leaves_to_ci_is_named_only_in_ci_s_files
    scripts = Tracked.files(ROOT, ".github/**").select { |path| Impact::CI_SCRIPTS.match?(path) }
    refute_empty scripts

    scripts.each do |script|
      named = Tracked.files(ROOT, "**").reject { |path| path.start_with?(".github/") || repository_only?(path) }.select do |path|
        full = File.join(ROOT, path)
        File.file?(full) && File.binread(full).each_line.any? { |line| !line.lstrip.start_with?("#") && line.include?(File.basename(script)) }
      end

      assert_empty named, "these files contain #{script}'s name outside a comment, though Impact::CI_SCRIPTS leaves it to CI"
    end
  end

  # The hook can reach a task of Impact::CI_TASK_FILES, which Impact leaves
  # to CI, only through another task that needs it, a file that loads or
  # calls its code (TaskFileReach), or a file that names it.
  def test_the_hook_reaches_nothing_in_the_tasks_impact_leaves_to_ci
    tasks = answers.fetch("ci_tasks")
    refute_empty tasks
    tasks.each { |name, files| assert_empty files - Impact::CI_TASK_FILES, "#{name} is defined beside the tasks only CI runs" }
    assert_empty answers.fetch("need_ci_tasks"), "these tasks need one only CI runs"

    reach = TaskFileReach.new(ROOT, answers.fetch("check_files").merge("the hook's rakes" => answers.fetch("hook_files")))
    Impact::CI_TASK_FILES.each do |path|
      assert_empty reach.checks(path), "#{path} holds code these run, though Impact::CI_TASK_FILES leaves it to CI"
    end

    readers = Tracked.files(ROOT, "Rakefile", "tasks/*", "bin/*", ".githooks/*") - Impact::CI_TASK_FILES
    named = readers.select do |path|
      File.foreach(File.join(ROOT, path)).any? { |line| !line.lstrip.start_with?("#") && tasks.keys.any? { |name| line.match?(/(?<![\w:])#{Regexp.escape(name)}(?![\w:])/) } }
    end
    assert_empty named, "these files contain the name of a task only CI runs outside a comment"
  end

  # The step of ci.yml whose packages the hook brings on Linux is the one
  # Impact runs every check for.
  def test_impact_watches_the_step_the_hook_reads
    assert_equal LinuxEnv::STEP, Impact::Workflow::HOOK_STEP
  end

  # A change to a job of ci.yml that Impact::CI_JOBS lists can't change a
  # check's result: the job runs no rake task but those of the work its
  # entry names, it holds no step the hook reads (LinuxEnv::STEP), and no
  # job outside the list needs it, so none reads its outputs or waits on
  # its result.
  def test_each_ci_job_impact_leaves_out_runs_no_check_and_feeds_no_job_that_does
    jobs = YAML.safe_load_file(File.join(ROOT, Impact::Workflow::PATH), aliases: true).fetch("jobs")
    tasks = { "option_sets" => /\Agate:option_sets\[/, "precompiled" => /\Apackage:(?:native|deliver):/ }

    Impact::CI_JOBS.each do |name, reach|
      job = jobs.fetch(name) { flunk "ci.yml has no job #{name}, which Impact::CI_JOBS lists" }
      steps = job.fetch("steps", [])
      run = steps.filter_map { |step| step["run"] }.join("\n")
      named = run.scan(/"([\w:]+(?:\[[^\]"]*\])?)"/).flatten.grep(/:/)
      allowed = reach.map { |each| tasks.fetch(each) }

      assert_equal reach.empty?, !run.match?(/\brake\b/), "#{name} runs rake: #{reach.inspect}"
      assert_empty named.reject { |task| allowed.any? { |pattern| pattern.match?(task) } }, "#{name} runs tasks beyond #{reach.inspect}"
      refute_includes steps.map { |step| step["name"] }, LinuxEnv::STEP, name
    end
    jobs.except(*Impact::CI_JOBS.keys).each do |name, job|
      assert_empty Array(job["needs"]) & Impact::CI_JOBS.keys, "#{name}, which Impact::CI_JOBS leaves out, needs these jobs it lists"
    end
  end

  # The derivation finds what it should: compile.rake's extension tasks
  # are what the tests compile, and the helpers reach through a constant,
  # a method, a require, or a path in a string.
  def test_the_derivation_follows_definitions_constants_methods_requires_and_paths
    reach = TaskFileReach.new(ROOT, answers.fetch("check_files"))

    assert_includes reach.checks("tasks/compile.rake"), "test"
    assert_includes reach.checks("tasks/cargo_output.rb"), "lint:rust"
    assert_includes reach.checks("tasks/rust.rake"), "test"
    assert_includes reach.checks("tasks/test_watchdog_guard.rb"), "test"
    assert_includes reach.checks("tasks/rbs_parity.rb"), "lint:rbs"
    assert_includes reach.checks("tasks/lint.rb"), "lint:rbs"
    assert_empty reach.checks("tasks/crate_watch.rb")
  end

  # Which checks each lint tool's command runs in.
  TOOL_CHECKS = { "rubocop" => %w[rubocop], "steep" => %w[steep] }.freeze

  # The files of a tool's gem that the Rakefile may load, since they define
  # only the tool's own rake tasks: RuboCop's requires rake alone, and
  # loads RuboCop when its task runs.
  RAKE_TASK_FEATURES = { "rubocop" => %w[rubocop/rake_task] }.freeze

  # A gem Impact::TOOL_GEMS lists reaches only the checks it lists: only
  # the tools named in TOOL_CHECKS depend on it, it is no default gem
  # (which Bundler would hand any process that requires it), the
  # Rakefile loads none of it but a tool's rake tasks (RAKE_TASK_FEATURES),
  # and no gem's code or tests, and no task, requires it.
  def test_each_tool_gem_is_one_only_the_tools_that_run_in_its_checks_load
    lock = Bundler::LockfileParser.new(File.read(File.join(ROOT, "Gemfile.lock")))
    specs = lock.specs.group_by(&:name)
    closure = lambda do |names|
      seen = Set.new
      queue = names.to_a.dup
      until queue.empty?
        name = queue.shift
        queue.concat(specs.fetch(name, []).flat_map { |spec| spec.dependencies.map(&:name) }) if seen.add?(name)
      end
      seen
    end
    roots = lock.dependencies.keys.to_h { |root| [root, closure.call([root])] }
    defaults = Gem::Specification.default_stubs.map(&:name)
    required = closure.call(RequiredGems.new(ROOT, ignoring: RAKE_TASK_FEATURES.values.flatten).names)

    Impact::TOOL_GEMS.each do |name, checks|
      assert specs.key?(name), "#{name} is not in Gemfile.lock"
      refute_includes defaults, name, "#{name} is a default gem of Ruby #{RUBY_VERSION}'s"
      assert_empty answers.fetch("rakefile_features").fetch(name, []) - RAKE_TASK_FEATURES.fetch(name, []),
        "the Rakefile loads these files of #{name}"
      refute_includes required, name, "a gem's code or tests, or a task, requires #{name}"
      roots.each do |root, reached|
        next unless reached.include?(name)

        assert TOOL_CHECKS.key?(root), "#{root}, which no check of TOOL_CHECKS runs, depends on #{name}"
        assert_empty TOOL_CHECKS.fetch(root) - checks, "#{name} is a dependency of #{root}'s"
      end
    end
  end

  # The checks whose code each file in tasks/ holds, from the tasks each
  # check reaches (the child rake's check_files) and the names the code in
  # tasks/ defines and uses. A file reaches a check when one of the check's
  # tasks is defined there, when a gem's tests load it (the tests check) or
  # its code does (every check), or when a file the check reaches uses a
  # constant or calls a method with no receiver that the file defines,
  # loads it with require_relative, or loads or runs it from a string: a
  # test process's <tt>require "tasks/x"</tt>, or <tt>"x.rb"</tt> beside
  # the file that names it. Matching by name finds more than a call graph
  # would, which only widens a check.
  class TaskFileReach
    # [root] The repository.
    # [check_files] Each check's files from the child rake.
    def initialize(root, check_files)
      @root = root
      @uses = Dir[File.join(root, "tasks/*.{rb,rake}")].to_h do |path|
        [path.delete_prefix("#{root}/"), Names.new.tap { |names| Prism.parse_file(path).value.accept(names) }]
      end
      # Each file's needs are found once, for all the checks. Found again for
      # each check, they make a test that builds this slow enough to pass the
      # watchdog's limit under the gate's load (setdef/Ferro#369).
      @needs = @uses.transform_values { |names| used(names) }
      tests = loaded_by(root, "gems/*/test/**/*.rb")
      code = loaded_by(root, "gems/*/{lib,ext}/**/*.rb")
      @reached = check_files.to_h { |check, files| [check, close(files + code + ((check == "test") ? tests : []))] }
    end

    # The checks whose code +path+ holds.
    def checks(path)
      @reached.select { |_, files| files.include?(path) }.keys
    end

    private def loaded_by(root, pattern)
      Dir[File.join(root, pattern)].flat_map { |path| File.read(path).scan(%r{\brequire ["']tasks/(\w+)["']}).flatten }
        .uniq.map { |name| "tasks/#{name}.rb" }
    end

    private def close(files)
      reached = Set.new(files)
      queue = files.dup
      until queue.empty?
        @needs.fetch(queue.shift, []).each { |file| queue << file if reached.add?(file) }
      end
      reached
    end

    private def used(names)
      @uses.select do |file, defined|
        base = File.basename(file, ".*")
        loading = %r{\brequire ["']tasks/#{base}["']|\A#{base}\.(?:rb|rake)\z}
        names.constants.intersect?(defined.defines) ||
          names.calls.intersect?(defined.methods) ||
          names.relatives.include?(File.basename(file)) ||
          names.strings.any? { |text| text.match?(loading) }
      end.keys
    end

    # What one file defines and uses, by name.
    class Names < Prism::Visitor
      # Constants and methods the file defines at its top level.
      attr_reader :defines, :methods

      # Constants it uses, methods it calls with no receiver, files it
      # loads with require_relative, and its strings.
      attr_reader :constants, :calls, :relatives, :strings

      def initialize
        super
        @defines = Set.new
        @methods = Set.new
        @constants = Set.new
        @calls = Set.new
        @relatives = Set.new
        @strings = []
        @depth = 0
      end

      def visit_class_node(node)
        define(node.constant_path) { super }
      end

      def visit_module_node(node)
        define(node.constant_path) { super }
      end

      def visit_constant_write_node(node)
        @defines << node.name.to_s if @depth.zero?
        super
      end

      def visit_def_node(node)
        @methods << node.name.to_s if @depth.zero? && node.receiver.nil?
        super
      end

      def visit_constant_read_node(node)
        @constants << node.name.to_s
        super
      end

      def visit_constant_path_node(node)
        @constants.merge(node.slice.delete_prefix("::").split("::").first(1))
        super
      end

      def visit_call_node(node)
        if node.receiver.nil?
          @calls << node.name.to_s
          argument = node.arguments&.arguments&.first
          @relatives << File.basename(argument.unescaped).sub(/(?<!\.rb)\z/, ".rb") if node.name == :require_relative && argument.is_a?(Prism::StringNode)
        end
        super
      end

      def visit_string_node(node)
        @strings << node.unescaped
        super
      end

      private def define(path)
        @defines << path.slice.delete_prefix("::").split("::").first if @depth.zero?
        @depth += 1
        yield
      ensure
        @depth -= 1
      end
    end
  end

  private def repository_only?(path)
    Impact::REPOSITORY_ONLY.any? { |pattern| pattern.match?(path) }
  end

  # The files each Ruby file git tracks loads by a string: a
  # require_relative from the file's folder, and a require or load from the
  # repository's root, which each gem's tests have on their load path. For a
  # gem's file, also the files under gems/ that it names as a path, whether
  # it reads them or not (PathStrings), so that a test that reads another
  # gem's document with File.read counts. A path built from a variable or a
  # constant that holds the other gem's folder is not found. A gem's vendor
  # folder contains a crate's files, which no check runs as Ruby.
  class Loads
    # [root] The repository.
    def initialize(root)
      @root = root
      ruby = Tracked.files(root, "**/*.rb", "**/*.rake", "**/*.gemspec", "Rakefile", "Steepfile", "bin/*")
      @loads = ruby.reject { |path| path.match?(%r{\Agems/[^/]+/vendor/}) }.to_h do |path|
        text = File.read(File.join(root, path))
        loaded = text.scan(/^[^#\n]*\b(require_relative|require|load)\b\s*\(?\s*["']([^"'#]+)["']/).map { |call, name| resolve(path, call, name) }
        [path, loaded + named(path, text)]
      end
    end

    # The files outside +folder+, relative to the repository, that load or
    # name a file in it, or name +folder+ itself, a file or a folder that
    # ends in a slash.
    def into(folder)
      @loads.reject { |path, _| path.start_with?(folder) }.select { |_, loaded| loaded.any? { |name| name.start_with?(folder) } }.keys
    end

    private def resolve(path, call, name)
      base = (call == "require_relative") ? File.dirname(File.join(@root, path)) : @root
      File.expand_path(name, base).delete_prefix("#{@root}/")
    end

    # What a gem's file +path+ names under gems/, resolved from its folder,
    # its gem's, and the repository's, a folder with a slash after it.
    private def named(path, text)
      gem = path[%r{\Agems/[^/]+}]
      return [] unless gem

      strings = PathStrings.new.tap { |visitor| Prism.parse(text).value.accept(visitor) }.strings
      bases = [File.dirname(path), gem, "."].map { |base| File.expand_path(base, @root) }
      strings.product(bases).filter_map do |string, base|
        full = File.expand_path(string, base)
        name = full.delete_prefix("#{@root}/")
        (File.directory?(full) ? "#{name}/" : name) if name.start_with?("gems/") && File.exist?(full)
      end
    end
  end

  # The strings in a Ruby file that can be a relative path: each string
  # literal, and for each File.join the literals among its arguments, joined.
  class PathStrings < Prism::Visitor
    # What a relative path in this repository is spelled with.
    PATH = %r{\A[\w.\-/]+\z}

    attr_reader :strings

    def initialize
      super
      @strings = []
    end

    def visit_string_node(node)
      add(node.unescaped)
      super
    end

    def visit_call_node(node)
      if node.name == :join && node.receiver&.slice == "File"
        add(node.arguments&.arguments.to_a.grep(Prism::StringNode).map(&:unescaped).join("/"))
      end
      super
    end

    private def add(string)
      @strings << string if string.valid_encoding? && !string.empty? && string.match?(PATH)
    end
  end

  # The gems Gemfile.lock locks that a file in a gem's lib, test, or ext,
  # or in tasks/, requires: each feature a require names, found in the
  # bundle's gems' require paths.
  class RequiredGems
    # [root] The repository.
    # [ignoring] Features to leave out.
    def initialize(root, ignoring: [])
      # Those git lists: an ignored folder in the working tree is no part of the repository.
      pathspecs = %w[gems/*/lib gems/*/test gems/*/ext tasks].product(%w[rb rake]).map { |dir, extension| "#{dir}/**/*.#{extension}" }
      @files = Tracked.files(root, *pathspecs).map { |path| File.join(root, path) }.reject { |path| path.include?("/vendor/") }
      @ignoring = ignoring
    end

    # The names of the gems those features are in.
    def names
      features = @files.flat_map { |path| File.read(path).scan(/^\s*require\s*\(?\s*["']([^"']+)["']/).flatten }.uniq - @ignoring
      Gem.loaded_specs.values.select do |spec|
        features.any? { |feature| spec.full_require_paths.any? { |dir| Dir.exist?(dir) && !Dir[File.join(dir, "#{feature}.*")].empty? } }
      end.map(&:name)
    end
  end
end
