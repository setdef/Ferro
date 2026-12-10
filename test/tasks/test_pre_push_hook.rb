# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

require "test_helper"
require "open3"
require "stringio"
require "tmpdir"
require "yaml"
require_relative "../../tasks/setup"

# Tests .githooks/pre-push (docs/contributors/design/gate.md, "The pre-push hook"): which pushes run the
# gate, which it refuses, that it sets Ferro up first, and that it runs the
# gate as ci.yml does, with mise's tools. Each test hands the real hook the
# lines git would, in a real repository, or pushes through it with a real
# git push, with stand-ins for tasks/setup.rb, bin/linux-env, mise, bundle,
# and xvfb-run that log their arguments and their environment. Each test
# runs the hook and the stand-ins with sh, as git does on Windows, so they
# run on every system; the stand-ins are written with LF line endings,
# which sh needs and Ruby on Windows would otherwise turn into CRLF.
class TestPrePushHook < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)
  HOOK = File.join(ROOT, ".githooks/pre-push")
  ZERO = "0" * 40

  # A command that logs its name and arguments, one line a call, keeps the
  # environment it was given and the checkout it ran in, as git names it
  # (sh's own pwd would be an MSYS2 path on Windows, which Ruby cannot
  # read), and exits with GATE_STATUS, or 0. A call
  # that MISE_ENV is set for, as the run on Ruby 4.0 makes, logs
  # "[ruby40] " first, keeps its environment in a file of its own, says
  # something, and exits with RUBY40_STATUS instead. With RENDEZVOUS set,
  # bundle waits for the other run's bundle, so a hook that ran the two
  # one after the other would fail here. Each call is one write to the log,
  # since the two runs append to it at once. (On Linux the gate's xvfb-run
  # stands where bundle does elsewhere.)
  LOGGER = <<~SH
    #!/bin/sh
    dir=$(dirname "$0")
    line=$(basename "$0"); [ -z "$MISE_ENV" ] || line="[$MISE_ENV] $line"
    for a in "$@"; do line="$line $a"; done
    echo "$line" >> "$dir/log"
    env > "$dir/env$MISE_ENV"
    git rev-parse --show-toplevel > "$dir/checkout$MISE_ENV"
    if [ -n "$RENDEZVOUS" ] && { [ "$(basename "$0")" = bundle ] || [ "$(basename "$0")" = xvfb-run ]; }; then
      : > "$dir/met$MISE_ENV"
      n=0
      while [ ! -e "$dir/met" ] || [ ! -e "$dir/metruby40" ]; do
        n=$((n + 1))
        [ "$n" -lt 100 ] || { echo "the other run did not start while this one ran" >&2; exit 9; }
        sleep 0.1
      done
    fi
    [ -z "$GATE_COMMITS" ] || [ -n "$MISE_ENV" ] || git -c user.name=ferro -c user.email=ferro@localhost -c commit.gpgSign=false commit --quiet --allow-empty --message "made while the gate ran"
    if [ -n "$MISE_ENV" ]; then
      echo "ruby 4.0 tests said this"
      if [ -n "$RUBY40_LANE_FAILED" ]; then
        i=0; while [ "$i" -lt 100 ]; do echo "later output $i"; i=$((i + 1)); done
        echo "Failed beside the other checks:"
        echo "the lane's failing test"
        i=0; while [ "$i" -lt 100 ]; do echo "the lane's output $i"; i=$((i + 1)); done
      fi
      exit "${RUBY40_STATUS:-0}"
    fi
    exit "${GATE_STATUS:-0}"
  SH

  # A bin/linux-env that marks the environment it hands on and runs the
  # command, as the real one does where nothing is missing.
  LINUX_ENV = <<~SH
    #!/bin/sh
    LINUX_ENV_RAN=1 exec "$@"
  SH

  # A mise that logs its arguments and runs what mise x is given, as the
  # real one does once its tools are installed.
  MISE = <<~SH
    #!/bin/sh
    line=mise; [ -z "$MISE_ENV" ] || line="[$MISE_ENV] $line"
    for a in "$@"; do line="$line $a"; done
    echo "$line" >> "$(dirname "$0")/log"
    [ "$1" = x ] && [ "$2" = -- ] || exit 0
    shift 2
    exec "$@"
  SH

  # A tasks/setup.rb that logs its arguments into LOG, says something, and
  # exits with SETUP_STATUS, or 0.
  SETUP = <<~RUBY
    File.open(ENV.fetch("LOG"), "a") { |log| log.puts([("[\#{ENV['MISE_ENV']}]" if ENV["MISE_ENV"]), "setup", *ARGV].compact.join(" ")) }
    puts "setup's last words"
    exit Integer(ENV.fetch(ENV["MISE_ENV"] ? "SETUP40_STATUS" : "SETUP_STATUS", "0"))
  RUBY

  # A bin/windows-env, which is a Ruby file that the hook starts through
  # mise x -- ruby, as it does on Windows: it logs its arguments, keeps
  # its environment, and exits with GATE_STATUS, or 0.
  WINDOWS_ENV = <<~'RUBY'
    File.open(ENV.fetch("LOG"), "a") { |log| log.puts([("[#{ENV['MISE_ENV']}]" if ENV["MISE_ENV"]), "windows-env", *ARGV].compact.join(" ")) }
    File.write(File.join(File.dirname(ENV.fetch("LOG")), "env#{ENV['MISE_ENV']}"),ENV.map { |name, value| "#{name}=#{value}\n" }.join)
    exit Integer(ENV.fetch("GATE_STATUS", "0"))
  RUBY

  # The variables a git hook passes on, which would point the git commands
  # here at the repository whose hook runs these tests.
  GIT_PLACE = %w[GIT_DIR GIT_INDEX_FILE GIT_WORK_TREE GIT_PREFIX GIT_COMMON_DIR].to_h { |name| [name, nil] }.freeze

  # Git as these tests run it: no one's own configuration or hooks.
  GIT_ALONE = GIT_PLACE.merge("GIT_CONFIG_GLOBAL" => File::NULL, "GIT_CONFIG_NOSYSTEM" => "1").freeze

  RUBY40_CALL = /\A\[ruby40\] /

  LINUX = RbConfig::CONFIG["host_os"].include?("linux")

  # The repository every test starts from, with the one commit that each
  # one's +@first+ names, made once for all of them: a test that made it
  # started five git processes first. A test copies it.
  def self.base_repository
    @base_repository ||= begin
      dir = File.realpath(Dir.mktmpdir("pre_push_base"))
      Minitest.after_run { FileUtils.rm_rf(dir) }
      git = lambda do |*arguments|
        settings = %w[user.name=ferro user.email=ferro@localhost commit.gpgSign=false core.hooksPath=].flat_map { |setting| ["-c", setting] }
        printed, status = Open3.capture2e(GIT_ALONE, "git", *settings, *arguments, chdir: dir)
        raise "git #{arguments.join(' ')} failed: #{printed}" unless status.success?

        printed.strip
      end
      git.call("init", "--quiet", "--template=", "--initial-branch", "trunk")
      FileUtils.mkdir_p([File.join(dir, "bin"), File.join(dir, "tasks")])
      { "bin/linux-env" => LINUX_ENV, "tasks/setup.rb" => SETUP }.each do |path, script|
        File.binwrite(File.join(dir, path), script)
        File.chmod(0o755, File.join(dir, path))
      end
      # The hook writes what tasks/setup.rb prints under tmp/, which git ignores.
      File.binwrite(File.join(dir, ".gitignore"), "/tmp/\n")
      File.write(File.join(dir, "file"), "one")
      git.call("add", "bin/linux-env", "tasks/setup.rb", ".gitignore", "file")
      git.call("commit", "--quiet", "--message", "one")
      [dir, git.call("rev-parse", "HEAD")].freeze
    end
  end

  def setup
    @dir = File.realpath(Dir.mktmpdir("pre_push"))
    @bin = File.join(@dir, "bin")
    Dir.mkdir(@bin)
    { "bundle" => LOGGER, "xvfb-run" => LOGGER, "mise" => MISE }.each { |name, script| stand_in(name, script) }
    @repo = File.join(@dir, "repo")
    base, @first = self.class.base_repository
    FileUtils.cp_r(base, @repo, preserve: true)
  end

  def teardown
    FileUtils.rm_rf(@dir) if @dir
  end

  private def stand_in(name, script)
    File.binwrite(File.join(@bin, name), script)
    File.chmod(0o755, File.join(@bin, name))
  end

  # The hook tells Linux from the rest by uname -s, so a stand-in for it
  # that answers Linux runs the hook's Linux branch on any system.
  private def as_linux
    stand_in("uname", "#!/bin/sh\necho Linux\n")
  end

  # The Rubies the stand-ins start (tasks/setup.rb and bin/windows-env, as
  # mise x -- ruby) use nothing but Ruby's core, so they start without
  # RubyGems, and without the -rbundler/setup that the rake running these
  # tests puts in RUBYOPT: loading both took 0.2 to 0.7 s of CPU each time,
  # against 0.02 to 0.05 s without them, and a push starts two.
  RUBY_ALONE = { "RUBYOPT" => "--disable-gems" }.freeze

  private def env(extra = {})
    GIT_ALONE.merge(RUBY_ALONE).merge("PATH" => "#{@bin}#{File::PATH_SEPARATOR}#{ENV.fetch('PATH')}", "OS" => nil, "MISE_ENV" => nil,
      "LOG" => File.join(@bin, "log")).merge(extra)
  end

  private def git(*, chdir: @repo, hooks: File::NULL)
    settings = %W[user.name=ferro user.email=ferro@localhost commit.gpgSign=false core.hooksPath=#{hooks}]
      .flat_map { |setting| ["-c", setting] }
    printed, status = Open3.capture2e(env, "git", *settings, *, chdir:)

    assert_predicate status, :success?, printed
    printed.strip
  end

  # Commits a change to the tracked file, and returns the commit.
  private def commit(text)
    File.write(File.join(@repo, "file"), text)
    git("add", "file")
    git("commit", "--quiet", "--message", text)
    git("rev-parse", "HEAD")
  end

  # Runs the hook as git does for a push of +refs+, each a line of
  # <tt>local_ref local_sha remote_ref remote_sha</tt>, and returns what it
  # printed and its status.
  private def push(*refs, extra: {})
    Open3.capture2e(env(extra), "sh", HOOK, "origin", "git@example.com:ferro.git", stdin_data: refs.map { |ref| "#{ref}\n" }.join, chdir: @repo)
  end

  # What the stand-ins were called with, one line a call, for the gate.
  private def calls
    log_lines.grep_v(RUBY40_CALL)
  end

  # And for the run on Ruby 4.0, without the mark that tells it apart.
  private def ruby40_calls
    log_lines.grep(RUBY40_CALL).map { |line| line.delete_prefix("[ruby40] ") }
  end

  private def log_lines
    log = File.join(@bin, "log")
    File.exist?(log) ? File.readlines(log, chomp: true) : []
  end

  # The environment the gate's command was given. A variable whose value
  # spans lines, as an exported shell function's does, goes on over lines
  # that name no variable; only a line that begins one is read.
  private def gate_env(file = "env")
    File.readlines(File.join(@bin, file), chomp: true).grep(/\A[A-Za-z_][A-Za-z0-9_]*=/).to_h { |line| line.split("=", 2) }
  end

  # Whether the gate's command, or with +run+ "ruby40" the other run's, ran
  # in the checkout +dir+.
  private def ran_in?(dir, run = "")
    File.identical?(dir, File.read(File.join(@bin, "checkout#{run}")).strip)
  end

  # The calls a push that runs the gate makes: setup, which is bin/setup's
  # two lines with --gate, then the gate through mise, which runs the
  # stand-in that logs it, for what changed since +base+, the commit the
  # push replaces (docs/contributors/design/gate.md, "The base"), or for everything with none.
  private def gate(base = "")
    command = "#{LINUX ? 'xvfb-run --auto-servernum bundle exec rake' : 'bundle exec rake'} gate:affected[#{base}]"
    [*setup_calls, "mise x -- #{'bin/linux-env ' if LINUX}#{command}", command]
  end

  private def setup_calls
    ["mise trust -q mise.toml", "mise x -- ruby tasks/setup.rb --gate", "setup --gate"]
  end

  # What the run on Ruby 4.0 calls, in its own checkout: it trusts both
  # mise files, sets up, and runs the tests that leave the desktop alone,
  # for what changed since +base+, as the gate does.
  private def ruby40(windows: false, base: "")
    tests = "bundle exec rake test:affected[#{base}]"
    command = if windows
      "mise x -- ruby bin/windows-env #{tests}"
    else
      "mise x -- #{'bin/linux-env ' if LINUX}#{tests}"
    end
    [
      "mise trust -q mise.toml",
      "mise trust -q mise.ruby40.toml",
      "mise x -- ruby tasks/setup.rb --gate",
      "setup --gate",
      command,
      windows ? "windows-env #{tests}" : tests,
]
  end

  # CI's gate step with the tasks the hook chooses in place of the ones
  # CI's job chooses (rake "$GATE").
  private def hook_tasks(step)
    step.sub('"$GATE"', '"$@"')
  end

  private def ci_step(name)
    workflow = YAML.safe_load_file(File.join(ROOT, ".github/workflows/ci.yml"))
    workflow.fetch("jobs").values.flat_map { |job| job.fetch("steps", []) }.find { |step| step["name"] == name }.fetch("run")
  end

  private def ci_env(name)
    workflow = YAML.safe_load_file(File.join(ROOT, ".github/workflows/ci.yml"))
    workflow.fetch("jobs").values.flat_map { |job| job.fetch("steps", []) }.find { |step| step["name"] == name }.fetch("env")
  end

  def test_a_push_that_moves_a_branch_to_the_checked_out_commit_runs_the_gate
    output, status = push("refs/heads/trunk #{@first} refs/heads/trunk #{ZERO}")

    assert_predicate status, :success?, output
    assert_equal gate, calls
  end

  # The hook exists to stop a push whose gate fails.
  def test_a_gate_that_fails_refuses_the_push_with_its_status
    output, status = push("refs/heads/trunk #{@first} refs/heads/trunk #{ZERO}", extra: { "GATE_STATUS" => "7" })

    assert_equal 7, status.exitstatus, output
    assert_equal gate, calls
  end

  # git names the local side as it was typed, HEAD included, so the hook
  # reads the remote side, which is always a full ref.
  def test_a_branch_pushed_by_another_name_runs_the_gate_too
    output, status = push("HEAD #{@first} refs/heads/trunk #{ZERO}")

    assert_predicate status, :success?, output
    assert_equal gate, calls
  end

  # The hook may be all that runs in a fresh checkout, as on a CI runner, so
  # it sets Ferro up itself, and only once the push is one it will gate.
  def test_it_sets_ferro_up_for_the_gate_before_running_it
    output, status = push("refs/heads/trunk #{@first} refs/heads/trunk #{ZERO}")

    assert_predicate status, :success?, output
    assert_equal setup_calls, calls.first(3)
    assert_includes File.read(File.join(@repo, "tmp/pre-push-setup.log")), "setup's last words"
  end

  # A setup that fails would leave the gate to fail for a reason that is
  # not the push's, so the push stops there, with what setup said last.
  def test_a_setup_that_fails_refuses_the_push_before_the_gate_and_shows_what_it_said
    output, status = push("refs/heads/trunk #{@first} refs/heads/trunk #{ZERO}", extra: { "SETUP_STATUS" => "3" })

    assert_equal 3, status.exitstatus, output
    assert_equal setup_calls, calls
    assert_includes output, "setup's last words"
    assert_includes output, "pre-push: tasks/setup.rb --gate failed with status 3; all it printed is in tmp/pre-push-setup.log."
  end

  # Nothing activates mise where the hook runs from a fresh checkout, so
  # the gate runs with the tools mise.toml pins through mise x. It runs
  # CI's command with the tasks the hook chooses.
  def test_the_hook_runs_the_gate_as_ci_runs_it_on_linux_and_elsewhere_with_mise_s_tools
    hook = File.read(HOOK)

    assert_includes hook, "      mise x -- bin/linux-env #{hook_tasks(ci_step('Run the gate under X11'))} ;;\n"
    assert_includes hook, "    *) mise x -- #{hook_tasks(ci_step('Run the gate'))} ;;\n"
  end

  # The gate diffs the push against the commit it replaces on the remote,
  # which git's ref line gives, and checks what that diff can affect.
  def test_the_gate_and_the_run_on_ruby_4_0_check_what_changed_since_the_commit_the_push_replaces
    second = commit("two")
    output, status = push("refs/heads/trunk #{second} refs/heads/trunk #{@first}")

    assert_predicate status, :success?, output
    assert_equal gate(@first), calls
    assert_equal ruby40(base: @first), ruby40_calls
  end

  def test_branches_that_replace_one_commit_share_it_as_the_base
    second = commit("two")
    output, status = push("refs/heads/trunk #{second} refs/heads/trunk #{@first}", "HEAD #{second} refs/heads/other #{@first}")

    assert_predicate status, :success?, output
    assert_equal gate(@first), calls
  end

  # With no one commit to diff against, the gate gets no base and runs
  # every check: a new branch replaces none, and branches that replace
  # different commits have no one base.
  def test_a_new_branch_or_branches_that_replace_different_commits_run_every_check
    second = commit("two")
    third = commit("three")
    [
      ["refs/heads/trunk #{third} refs/heads/trunk #{ZERO}"],
      ["refs/heads/trunk #{third} refs/heads/trunk #{@first}", "refs/heads/other #{third} refs/heads/other #{second}"],
      ["refs/heads/trunk #{third} refs/heads/trunk #{@first}", "refs/heads/other #{third} refs/heads/other #{ZERO}"],
    ].each do |refs|
      output, status = push(*refs)

      assert_predicate status, :success?, output
      assert_equal gate, calls, refs.inspect
      assert_equal ruby40, ruby40_calls, refs.inspect
      File.delete(File.join(@bin, "log"))
    end
  end

  # Windows sets OS for every process, and MSYS2's bash passes it on. There
  # the gate runs as ci.yml's Windows job runs it: through bin/windows-env,
  # which sets what the job's earlier steps set for Rust and bindgen, with
  # the step's own variables for Windows.
  def test_on_windows_the_gate_runs_through_windows_env_with_ci_s_variables
    FileUtils.mkdir_p(File.join(@repo, "bin"))
    File.binwrite(File.join(@repo, "bin/windows-env"), WINDOWS_ENV)
    git("add", "bin/windows-env")
    git("commit", "--quiet", "--message", "windows-env")
    head = git("rev-parse", "HEAD")
    output, status = push("refs/heads/trunk #{head} refs/heads/trunk #{@first}", extra: { "OS" => "Windows_NT" })

    assert_predicate status, :success?, output
    command = "bundle exec rake gate:affected[#{@first}]"

    assert_equal [*setup_calls, "mise x -- ruby bin/windows-env #{command}", "windows-env #{command}"], calls
    step = ci_env("Run the gate")

    assert_equal step.fetch("A"), gate_env["A"]
  end

  # arboard takes a Wayland desktop before an X display, so on a Wayland
  # desktop the clipboard tests would write the desktop's own clipboard,
  # not Xvfb's.
  def test_on_linux_the_gate_is_kept_off_a_wayland_desktop
    as_linux
    output, status = push("refs/heads/trunk #{@first} refs/heads/trunk #{ZERO}", extra: { "WAYLAND_DISPLAY" => "wayland-0" })

    assert_predicate status, :success?, output
    refute_includes gate_env.keys, "WAYLAND_DISPLAY"
  end

  # The tooling's tests read the repository's tags (test_changelog_links.rb),
  # which a checkout on a build machine lacks. The hook marks its run, so
  # that test fails there where it would otherwise skip, and names the remote
  # the push goes to, which tasks/setup.rb fetches the tags from.
  def test_the_hook_marks_its_run_and_names_the_remote_for_setup
    output, status = push("refs/heads/trunk #{@first} refs/heads/trunk #{ZERO}")

    assert_predicate status, :success?, output
    assert_equal "1", gate_env["FERRO_PRE_PUSH"]
    assert_equal "origin", gate_env["FERRO_PUSH_REMOTE"]
    assert_equal "1", gate_env("envruby40")["FERRO_PRE_PUSH"]
  end

  # bin/linux-env brings ci.yml's packages where the system lacks them.
  def test_on_linux_the_gate_runs_through_bin_linux_env
    as_linux
    output, status = push("refs/heads/trunk #{@first} refs/heads/trunk #{ZERO}")

    assert_predicate status, :success?, output
    assert_equal "1", gate_env["LINUX_ENV_RAN"]
  end

  # Ruby 4.0 is supported but only CI ran it, after the push, so tests
  # that assumed Ruby 4.1 reached trunk. Before a push the hook also runs
  # the tests on Ruby 4.0 (MISE_ENV=ruby40 lays mise.ruby40.toml over
  # mise.toml), in a checkout of its own.
  def test_the_hook_also_runs_the_tests_on_ruby_4_0
    output, status = push("refs/heads/trunk #{@first} refs/heads/trunk #{ZERO}")

    assert_predicate status, :success?, output
    assert_equal ruby40, ruby40_calls
    assert_equal gate, calls
  end

  def test_on_windows_the_run_on_ruby_4_0_goes_through_windows_env_too
    FileUtils.mkdir_p(File.join(@repo, "bin"))
    File.binwrite(File.join(@repo, "bin/windows-env"), WINDOWS_ENV)
    git("add", "bin/windows-env")
    git("commit", "--quiet", "--message", "windows-env")
    head = git("rev-parse", "HEAD")
    output, status = push("refs/heads/trunk #{head} refs/heads/trunk #{@first}", extra: { "OS" => "Windows_NT" })

    assert_predicate status, :success?, output
    assert_equal ruby40(windows: true, base: @first), ruby40_calls
    assert_equal ci_env("Run the gate").fetch("A"), gate_env("envruby40")["A"]
  end

  # In one checkout the two Rubies would compile into the same gem lib
  # folders and the same target folder, and one's build would replace the
  # other's.
  def test_the_run_on_ruby_4_0_has_a_checkout_of_its_own_at_the_commit_pushed
    output, status = push("refs/heads/trunk #{@first} refs/heads/trunk #{ZERO}")

    assert_predicate status, :success?, output
    own = File.join(@repo, "tmp/ruby-4.0")

    assert ran_in?(own, "ruby40")
    assert ran_in?(@repo)
    assert_equal own, File.realpath(git("rev-parse", "--show-toplevel", chdir: own))
    assert_equal @first, git("rev-parse", "HEAD", chdir: own)
  end

  # The checkout stays between pushes, so its Cargo target is warm, and
  # moves to each commit pushed.
  def test_the_checkout_of_the_run_on_ruby_4_0_moves_to_the_next_commit_pushed
    push("refs/heads/trunk #{@first} refs/heads/trunk #{ZERO}")
    own = File.join(@repo, "tmp/ruby-4.0")
    FileUtils.mkdir_p(File.join(own, "tmp"))
    File.write(File.join(own, "tmp/kept"), "build output")
    second = commit("two")
    output, status = push("refs/heads/trunk #{second} refs/heads/trunk #{@first}")

    assert_predicate status, :success?, output
    assert_equal own, File.realpath(git("rev-parse", "--show-toplevel", chdir: own))
    assert_equal second, git("rev-parse", "HEAD", chdir: own)
    assert_path_exists File.join(own, "tmp/kept")
  end

  # The gate runs the desktop tests, and a second run would race it for
  # the clipboard, so the run on Ruby 4.0 leaves them out.
  def test_the_run_on_ruby_4_0_leaves_the_desktop_tests_out
    output, status = push("refs/heads/trunk #{@first} refs/heads/trunk #{ZERO}", extra: { "FERRO_DESKTOP" => "1" })

    assert_predicate status, :success?, output
    refute_includes gate_env("envruby40").keys, "FERRO_DESKTOP"
  end

  def test_only_the_run_on_ruby_4_0_has_mise_s_ruby40_environment
    output, status = push("refs/heads/trunk #{@first} refs/heads/trunk #{ZERO}")

    assert_predicate status, :success?, output
    assert_equal "ruby40", gate_env("envruby40")["MISE_ENV"]
    refute_includes gate_env.keys, "MISE_ENV"
  end

  # The push waits as long as the slower of the two, not for both.
  def test_the_two_runs_go_together
    output, status = push("refs/heads/trunk #{@first} refs/heads/trunk #{ZERO}", extra: { "RENDEZVOUS" => "1" })

    assert_predicate status, :success?, output
  end

  def test_a_run_on_ruby_4_0_that_fails_refuses_the_push_and_shows_what_it_said
    output, status = push("refs/heads/trunk #{@first} refs/heads/trunk #{ZERO}", extra: { "RUBY40_STATUS" => "5" })

    assert_equal 5, status.exitstatus, output
    assert_includes output, "pre-push: the tests on Ruby 4.0 failed with status 5; all they printed is in tmp/pre-push-ruby-4.0.log."
    assert_includes output, "ruby 4.0 tests said this"
    assert_equal gate, calls
  end

  # A rake that waited for lanes that ran beside it ends its log with what
  # failed in them, after output that can run to hundreds of lines, which
  # the end of the log alone would cut off.
  def test_a_run_on_ruby_4_0_whose_lane_failed_shows_what_failed_in_the_lane
    output, status = push("refs/heads/trunk #{@first} refs/heads/trunk #{ZERO}", extra: { "RUBY40_STATUS" => "1", "RUBY40_LANE_FAILED" => "1" })

    assert_equal 1, status.exitstatus, output
    assert_includes output, "the lane's failing test"
    assert_includes output, "the lane's output 99"
    refute_includes output, "later output 0\n"
  end

  # A failing gate does not hide the other run, and the push waits for it,
  # so nothing runs in the checkout that the next push moves.
  def test_a_gate_that_fails_still_waits_for_the_run_on_ruby_4_0
    output, status = push("refs/heads/trunk #{@first} refs/heads/trunk #{ZERO}", extra: { "GATE_STATUS" => "7", "RUBY40_STATUS" => "5" })

    assert_equal 7, status.exitstatus, output
    assert_includes output, "pre-push: the tests on Ruby 4.0 failed with status 5"
    assert_equal ruby40, ruby40_calls
  end

  def test_a_setup_that_fails_for_ruby_4_0_refuses_the_push_before_its_tests
    output, status = push("refs/heads/trunk #{@first} refs/heads/trunk #{ZERO}", extra: { "SETUP40_STATUS" => "4" })

    assert_equal 4, status.exitstatus, output
    assert_equal ruby40.first(4), ruby40_calls
  end

  # No gate runs for a tag, so no checkout is made for one either.
  def test_a_push_that_runs_no_gate_makes_no_checkout_for_ruby_4_0
    push("refs/tags/v1 #{@first} refs/tags/v1 #{ZERO}")

    refute_path_exists File.join(@repo, "tmp/ruby-4.0")
  end

  def test_a_tag_a_deleted_branch_and_no_ref_at_all_run_no_gate
    [
      ["refs/tags/v1 #{@first} refs/tags/v1 #{ZERO}"],
      ["(delete) #{ZERO} refs/heads/old #{@first}"],
      [],
    ].each do |refs|
      output, status = push(*refs)

      assert_predicate status, :success?, output
      assert_empty calls, refs.inspect
    end
  end

  def test_a_commit_that_is_not_the_one_checked_out_is_refused_before_the_gate
    second = commit("two")
    output, status = push("refs/heads/trunk #{@first} refs/heads/trunk #{ZERO}")

    refute_predicate status, :success?
    assert_includes output, "pre-push: refs/heads/trunk would get #{@first}, but the working tree is at #{second}."
    assert_empty calls
  end

  # One push may move several branches; each has to be the commit the gate
  # will test, the later ones too.
  def test_every_branch_in_a_push_is_checked_not_only_the_first
    second = commit("two")
    output, status = push(
      "refs/heads/trunk #{second} refs/heads/trunk #{@first}",
      "refs/heads/other #{@first} refs/heads/other #{ZERO}"
    )

    refute_predicate status, :success?
    assert_includes output, "pre-push: refs/heads/other would get #{@first}, but the working tree is at #{second}."
    assert_empty calls
  end

  # git hands a hook the commit a ref has when the push starts, but a
  # remote helper (https) resolves a name such as HEAD again once the
  # hook has passed, and sends what it names then. A commit made while
  # the gate ran would land unchecked, so the hook refuses it.
  def test_a_commit_made_while_the_gate_ran_refuses_the_push_it_would_ride_on
    ["HEAD", "refs/heads/trunk"].each do |local_ref|
      output, status = push("#{local_ref} #{git('rev-parse', 'HEAD')} refs/heads/trunk #{ZERO}", extra: { "GATE_COMMITS" => "1" })

      refute_predicate status, :success?, local_ref
      assert_includes output, "pre-push: #{local_ref} was #{@first[0, 12]} when the gate began and is #{git('rev-parse', 'HEAD')[0, 12]} now"
      assert_equal gate, calls.last(gate.size)
      File.delete(File.join(@bin, "log"))
      git("reset", "--quiet", "--hard", @first)
    end
  end

  # Where the hook runs on a copy of the commit that has no such ref, such
  # as a detached checkout of it, there is nothing to look up again.
  def test_a_ref_the_checkout_does_not_have_is_not_looked_up_again
    output, status = push("refs/heads/elsewhere #{@first} refs/heads/trunk #{ZERO}")

    assert_predicate status, :success?, output
    assert_equal gate, calls
  end

  def test_uncommitted_changes_are_refused_before_the_gate_staged_or_not
    [false, true].each do |staged|
      File.write(File.join(@repo, "file"), "edited, not committed")
      git("add", "file") if staged
      output, status = push("refs/heads/trunk #{@first} refs/heads/trunk #{ZERO}")

      refute_predicate status, :success?, "staged: #{staged}"
      assert_includes output, "pre-push: the working tree has uncommitted changes"
      assert_empty calls
    end
  end

  # The tests and the compiler read files git does not track, so a file
  # someone forgot to add would pass the gate here and be missing on CI.
  def test_an_untracked_file_is_refused_before_the_gate_and_named
    File.write(File.join(@repo, "forgotten.rb"), "not tracked")
    output, status = push("refs/heads/trunk #{@first} refs/heads/trunk #{ZERO}")

    refute_predicate status, :success?
    assert_includes output, "pre-push: the working tree has files git does not track"
    assert_includes output.lines(chomp: true), "forgotten.rb"
    assert_empty calls
  end

  def test_an_ignored_file_does_not_stop_the_push
    FileUtils.mkdir_p(File.join(@repo, "tmp"))
    File.write(File.join(@repo, "tmp/built"), "build output")
    output, status = push("refs/heads/trunk #{@first} refs/heads/trunk #{ZERO}")

    assert_predicate status, :success?, output
    assert_equal gate, calls
  end

  # From a worktree git hands a hook GIT_DIR, and with it every git the
  # gate runs would act on that worktree, whichever folder it ran in: the
  # tooling tests make repositories of their own. This pushes for real,
  # so the hook gets the environment git gives one.
  def test_a_real_push_from_a_worktree_runs_the_gate_with_no_repository_named
    remote = File.join(@dir, "remote.git")
    git("init", "--quiet", "--bare", remote, chdir: @dir)
    worktree = File.join(@dir, "worktree")
    git("worktree", "add", "--quiet", worktree)
    hooks = File.join(@dir, "hooks")
    Dir.mkdir(hooks)
    File.binwrite(File.join(hooks, "pre-push"), "#!/bin/sh\nexec \"#{HOOK}\" \"$@\"\n")
    File.chmod(0o755, File.join(hooks, "pre-push"))
    git("push", "--quiet", remote, "HEAD:refs/heads/trunk", chdir: worktree, hooks:)

    assert_equal gate, calls
    assert_empty gate_env.keys & GIT_PLACE.keys
    assert_equal @first, git("rev-parse", "refs/heads/trunk", chdir: remote)
  end

  # git runs a hook only if it is executable, and machines that run the
  # hook on a fresh checkout get the mode git recorded.
  def test_the_hook_is_tracked_as_executable
    listed, status = Open3.capture2(GIT_PLACE, "git", "ls-files", "--stage", "--", ".githooks/pre-push", chdir: ROOT)

    assert_predicate status, :success?
    assert_match(/\A100755 /, listed)
  end

  # tasks/setup.rb writes the stub every worktree's push runs, which hands
  # off to the hook of the worktree that pushes.
  private def write_stub
    Setup.new(root: @repo, env: {}, runner: Setup::Shell.new(env: GIT_ALONE), out: StringIO.new, err: StringIO.new).install_pre_push_stub
  end

  def test_the_stub_setup_writes_runs_the_hook_of_whichever_worktree_pushes
    hook = "#!/bin/sh\ntop=$(git rev-parse --show-toplevel)\nprintf '%s\\n' \"$top\" \"$@\" > \"$top/ran\"\n"
    FileUtils.mkdir_p(File.join(@repo, ".githooks"))
    File.binwrite(File.join(@repo, ".githooks/pre-push"), hook)
    File.chmod(0o755, File.join(@repo, ".githooks/pre-push"))
    git("add", ".githooks/pre-push")
    git("commit", "--quiet", "--message", "the hook")
    stub = write_stub
    worktree = File.join(@dir, "worktree")
    git("worktree", "add", "--quiet", worktree)

    [@repo, worktree].each do |pushing|
      output, status = Open3.capture2e(env, "sh", stub, "origin", "git@example.com:ferro.git", chdir: pushing)

      assert_predicate status, :success?, output
      top, *arguments = File.readlines(File.join(pushing, "ran"), chomp: true)

      assert File.identical?(pushing, top), "#{top} is not #{pushing}"
      assert_equal %w[origin git@example.com:ferro.git], arguments
    end
  end

  def test_the_stub_passes_a_push_from_a_commit_that_has_no_hook
    stub = write_stub
    output, status = Open3.capture2e(env, "sh", stub, "origin", "git@example.com:ferro.git", chdir: @repo)

    assert_predicate status, :success?, output
    assert_empty calls
  end

  # The whole path, for real: setup's stub, the hook this repository ships,
  # and a git push, which hands the hook its refs on standard input.
  # Without them the hook sees nothing to gate and lets the push through.
  def test_a_real_push_through_setups_stub_runs_the_shipped_hook_its_setup_and_the_gate
    FileUtils.mkdir_p(File.join(@repo, ".githooks"))
    FileUtils.cp(HOOK, File.join(@repo, ".githooks/pre-push"))
    git("add", ".githooks/pre-push")
    git("commit", "--quiet", "--message", "the shipped hook")
    write_stub
    remote = File.join(@dir, "remote.git")
    git("init", "--quiet", "--bare", remote, chdir: @dir)
    git("push", "--quiet", remote, "HEAD:refs/heads/trunk", hooks: File.join(@repo, ".git/hooks"))

    assert_equal gate, calls
    assert_equal git("rev-parse", "HEAD"), git("rev-parse", "refs/heads/trunk", chdir: remote)
  end
end
