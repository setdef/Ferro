# frozen_string_literal: true

require "open3"
require "prism"
require "yaml"

# What a push can affect, from the files it changes, and so which of the
# gate's checks, and of CI's other work for each gem, a CI run on trunk
# runs (docs/contributors/design/gate.md, "What a push can affect";
# Impact.since, "What a trunk run checks"). The pre-push hook runs the
# fewer checks HookChecks takes from it, and leaves the rest to CI.
#
# The whole gate checks all of Ferro's gems, which takes minutes, and a
# push to a busy trunk that takes minutes to check is often refused
# because trunk moved meanwhile. Each gem is its own Cargo workspace,
# gemspec, and Steep target, and no gem requires another, so a change
# inside one gem's folder can break only that gem's checks and the ones
# that read the whole repository. A file in tasks/ reaches the checks
# whose code it holds (TASK_FILES), and a gem Gemfile.lock locks reaches
# the checks that load it: one of these gems its own, a lint tool's those
# that run the tool (TOOL_GEMS), and an exception file those that load it
# (EXCEPTION_FILES). git's ignore rules reach the checks that ask git
# about untracked files (IGNORE_FILES). A gem's entry in
# tasks/ferro_gems.rb (GemList) and its gemspec line in Gemfile (Gemfile)
# reach that gem's checks, as its folder does. The documents, the
# repository's tests, and a workflow CI does not run reach only the checks
# every push runs (REPOSITORY_ONLY). The rest of the tooling, the bundle,
# and the pins are what every check runs on, so a change to any of them,
# or to a path no rule here names, runs every check.
#
# What only CI runs, ci.yml, its scripts (CI_SCRIPTS), and the tasks its
# jobs run (CI_TASK_FILES), the gate the hook runs reads none of, but for
# the step of ci.yml whose packages it brings on Linux
# (Workflow::HOOK_STEP). So a change there runs only the checks every push
# runs, and CI's run every check (#ci_reason), but a
# job of ci.yml that runs none of the gate's checks, which reaches only
# the CI work it does (CI_JOBS).
#
# CI's run on trunk makes the same choice for each gem from that gem's own
# base, the newest commit on which CI checked it and passed, and a
# scheduled run checks every gem, so what the hook leaves out is checked
# after the push, on a commit that already landed.
class Impact
  # Each check the gate runs, in its order, by the task that gate:every_gem
  # names, with the tasks that stand in for it when the gate
  # checks only some gems: a name with <tt>%s</tt> once for each selected
  # gem's short name, and any other name once, since it reads the whole
  # repository; a task of TOGETHER runs only when what it reads changed. The
  # Rakefile builds the gate from these keys, so a check added to the gate
  # is split by gem here or run whole, never dropped.
  CHECKS = {
    "compile:strict" => %w[compile:strict:%s],
    "test" => %w[test:repository test:%s],
    "rubocop" => %w[rubocop:changed],
    "steep" => %w[steep:%s steep:no_untyped],
    "lint:rbs" => %w[steep:no_untyped rbs:validate rbs:validate:%s rbs:parity:%s],
    "rdoc:check" => %w[rdoc:check],
    "docs:placement" => %w[docs:placement:%s],
    "docs:visibility" => %w[docs:visibility:%s],
    "docs:pages" => %w[docs:pages:%s],
    "reuse:lint" => %w[reuse:lint],
    "lint:rust" => %w[rust:clippy:%s rust:fmt:%s rust:on_stack:%s rust:no_allows],
    "pins:check" => %w[pins:check],
    "package:check" => %w[package:check:%s],
  }.freeze

  # The checks that read only files git tracks, and nothing a compile or a
  # test writes, so the pre-push gate runs them in a rake of their own,
  # beside the compiles and the tests (lint:static;
  # docs/contributors/design/gate.md, "Checks that run beside the others").
  # REUSE is not one of them: it lists the files git ignores once, as it
  # starts, and would find an extension a compile wrote meanwhile
  # unlicensed. Nor is the RBS check, whose parity half loads the compiled
  # extension.
  STATIC = %w[rubocop steep rdoc:check docs:placement pins:check].freeze

  # The tasks of CHECKS that read only files git tracks and the locked gems,
  # those of every platform and build on any system, so that they answer
  # alike on each, and CI runs them on Linux alone
  # (docs/contributors/design/gate.md, "The checks that run on Linux alone").
  SAME_EVERYWHERE = %w[
    rubocop:changed
    steep:%s
    steep:no_untyped
    rbs:validate
    rbs:validate:%s
    rdoc:check
    docs:placement:%s
    reuse:lint
    rust:fmt:%s
    rust:on_stack:%s
    rust:no_allows
    pins:check
  ].freeze

  # The checks that compare what RDoc lists with the gem as it loads, and
  # pass over a name Ruby doesn't define. So a system other than Linux runs
  # them only for a gem that documents something there alone
  # (FerroGem#documented_alone_on?; docs/contributors/design/gate.md, "The
  # documentation checks on other systems").
  DOCUMENTS = %w[docs:visibility:%s docs:pages:%s].freeze

  # The tasks that read several gems' files at once, so a change to one
  # gem can break them for another that no rule of this class links to it:
  # rbs validate of every gem's signatures finds a method that two gems
  # that do not need each other both declare. Each runs when the change
  # can reach it (#together?), beside the per-gem tasks, which alone find a
  # signature that names a type of a gem its own does not need.
  TOGETHER = %w[rbs:validate].freeze

  # The tasks every push runs, whichever gems it changes.
  WHOLE = (CHECKS.values.flatten.uniq.grep_v(/%s/) - TOGETHER).freeze

  # The settings of the docs sites, those of each gem and those the gems
  # share, which no check reads, so a change to one selects no gem.
  SITE_SETTINGS = %r{\A(?:gems/[^/]+/)?\.config/rdoculous/}

  # Paths that only the repository's checks read, the tasks every push runs
  # (WHOLE), so a change to one selects no gem: the documents, the agents'
  # skills, Cutter's settings, which only Cutter's jobs in CI read besides,
  # the repository's tests, which only test:repository runs, the crate
  # watch and the build cop, which GitHub runs apart from CI, and what
  # builds the docs sites (SITE_SETTINGS among them).
  REPOSITORY_ONLY = [
    %r{\Adocs/},
    %r{\A\.agents/},
    %r{\A\.claude/},
    /\A(?:README|AGENTS|CLAUDE|CONTRIBUTING|SECURITY)\.md\z/,
    %r{\A\.config/cutter\.yml\z},
    SITE_SETTINGS,
    # A deleted file, still in the diff from a gem's base older than that.
    %r{\Abin/docs\z},
    /\Amise\.docs\.toml\z/,
    # Only Ruby files: any other file there runs every check.
    %r{\Atest/.*\.rb\z},
    # ci.yml is not here: CI_JOBS says what each of its jobs reaches.
    %r{\A\.github/workflows/(?:build-cop|crate-watch|docs)\.yml\z},
  ].freeze

  # The files of a gem, relative to its folder, that only the gem's own
  # checks read, so a change to one checks the gem and not the gems that
  # need it (FerroGem#needs): its documents and its tests. The checks of a
  # gem that needs it read its code: its compile builds the gem's library
  # crates, ext/, vendor/, and Cargo files; RBS and Steep read its sig/; its
  # tests load its lib/; and its packaging check builds the gem's package
  # too, from what the gemspec packages. That package holds README.rdoc and
  # CHANGELOG.md, which the packaging check reads for that gem as the gem's
  # own packaging check does, so a fault there fails the gem's own check.
  OWN_FILES = [
    %r{\Adocs/},
    %r{\Atest/},
    /\AREADME\.rdoc\z/,
    /\ACHANGELOG\.md\z/,
  ].freeze

  # The checks a change to each file in tasks/ reaches, which then run for
  # every gem: those whose tasks are defined in the file, or call code
  # defined there. The checks every push runs whole are left out. The code
  # that chooses what the gate and CI check (this file, gate_part.rb,
  # checked_runs.rb, hook_checks.rb, macos_checks.rb) runs in no other
  # check: the pushed code chooses what its own push runs, so a full run
  # would prove nothing more. A file in tasks/ that is neither here nor in
  # SHARED_TASK_FILES runs every check.
  TASK_FILES = {
    "tasks/cargo_output.rb" => %w[compile:strict test lint:rbs docs:visibility docs:pages lint:rust package:check],
    "tasks/cargo_metadata.rb" => %w[test],
    "tasks/checked_runs.rb" => [],
    "tasks/class_lookups.rb" => %w[test],
    "tasks/accept_breaking_release.rb" => [],
    "tasks/codes.rake" => [],
    "tasks/compatibility_check.rb" => [],
    "tasks/compatible_releases.rb" => [],
    "tasks/crate_watch.rb" => [],
    "tasks/cutter_packages.rb" => [],
    "tasks/data_members.rb" => %w[test],
    "tasks/compile.rake" => %w[compile:strict test lint:rbs docs:visibility docs:pages package:check],
    "tasks/compile_record.rb" => %w[compile:strict test lint:rbs docs:visibility docs:pages package:check],
    "tasks/ferro_extension_task.rb" => %w[compile:strict test lint:rbs docs:visibility docs:pages package:check],
    "tasks/desktop.rb" => %w[test steep lint:rbs package:check],
    "tasks/doc_entries.rb" => %w[docs:placement docs:visibility docs:pages],
    "tasks/doc_pages.rb" => %w[docs:placement docs:visibility docs:pages],
    "tasks/doc_placement.rb" => %w[docs:placement docs:visibility docs:pages],
    "tasks/doc_visibility.rb" => %w[docs:placement docs:visibility docs:pages],
    "tasks/docs.rake" => %w[docs:placement docs:visibility docs:pages],
    "tasks/fixture_builds.rb" => %w[test],
    "tasks/gem_rdoc.rb" => %w[docs:placement docs:visibility docs:pages],
    "tasks/gem_uses.rb" => %w[package:check],
    "tasks/gate_part.rb" => [],
    "tasks/hook_checks.rb" => [],
    "tasks/impact.rb" => %w[rubocop rdoc:check],
    "tasks/keyboard_types_codes.rb" => [],
    "tasks/tao_keyboard.rb" => [],
    "tasks/late_tests.rb" => %w[test],
    "tasks/library_interface.rb" => [],
    "tasks/macos_checks.rb" => [],
    "tasks/lint.rake" => %w[rubocop rdoc:check],
    "tasks/lint.rb" => %w[test steep lint:rbs lint:rust package:check],
    "tasks/memory_limit.rb" => %w[test],
    "tasks/needs_check.rb" => [],
    "tasks/package.rake" => %w[package:check],
    "tasks/package_check.rb" => %w[package:check],
    "tasks/pin_check.rb" => [],
    "tasks/pins.rake" => [],
    "tasks/platform_gem.rb" => [],
    "tasks/precompiled.rake" => [],
    "tasks/precompiled_rubies.rb" => [],
    "tasks/rbs.rake" => %w[steep lint:rbs],
    "tasks/release_mix.rb" => [],
    "tasks/released_gems.rb" => [],
    "tasks/rbs_parity.rb" => %w[steep lint:rbs],
    "tasks/ruby_objects_on_heap.rb" => %w[test lint:rust package:check],
    "tasks/rust.rake" => %w[test lint:rust package:check],
    "tasks/steep_output.rb" => %w[steep lint:rbs],
    "tasks/system_libraries.rb" => [],
    "tasks/system_libraries.yml" => [],
    "tasks/termination.rb" => %w[test],
    "tasks/test.rake" => %w[test],
    "tasks/test_command.rb" => %w[test],
    "tasks/test_watchdog.rb" => %w[test],
    "tasks/test_watchdog_guard.rb" => %w[test],
    "tasks/unreleased_changes.rb" => [],
    "tasks/windows_dll.rb" => [],
  }.freeze

  # The files in tasks/ a change to which runs every check: the ones every
  # check runs on (ferro_gems.rb beyond its list of gems, which GemList
  # compares gem by gem, and the setup and environment scripts), the ones
  # that run the gate's checks (gate.rake, and the code it calls to run
  # checks beside each other and to check option sets), and the list of
  # Rubies the precompiled builds compile, which they read without a
  # require that PRECOMPILED follows.
  SHARED_TASK_FILES = %w[
    tasks/beside.rb
    tasks/clang_headers.rb
    tasks/ferro_gems.rb
    tasks/gate.rake
    tasks/linux_env.rb
    tasks/option_set_check.rb
    tasks/precompiled_rubies.yml
    tasks/setup.rb
    tasks/windows_env.rb
  ].freeze

  # The files in TASK_FILES that CI's precompiled builds load: the
  # package:native and package:deliver tasks' file and what it requires
  # from tasks/. No check of the gate's builds a precompiled gem, so a
  # change to one of these has CI build every gem's precompiled gems
  # (#precompiled_gems). The other files those builds load run every check
  # (SHARED_TASK_FILES, and the paths no rule names).
  PRECOMPILED = %w[
    tasks/cargo_output.rb
    tasks/compatibility_check.rb
    tasks/compatible_releases.rb
    tasks/desktop.rb
    tasks/gem_uses.rb
    tasks/library_interface.rb
    tasks/package_check.rb
    tasks/platform_gem.rb
    tasks/precompiled.rake
    tasks/precompiled_rubies.rb
    tasks/release_mix.rb
    tasks/released_gems.rb
    tasks/system_libraries.rb
    tasks/system_libraries.yml
    tasks/unreleased_changes.rb
    tasks/windows_dll.rb
  ].freeze

  # The checks whose tasks an option set's check runs for its gem
  # (OptionSetCheck::CORE and DESKTOP): a change that runs one of them for
  # every gem has CI check every gem's option sets (#option_set_gems).
  OPTION_SET_CHECKS = %w[test steep lint:rbs].freeze

  # The jobs of ci.yml that run none of the gate's checks, and that no job
  # which runs them needs, with the CI work a change to each reaches beyond
  # the checks every push runs: every gem's option sets (+option_sets+) or
  # precompiled builds (+precompiled+). The gate job runs the checks;
  # choose_gems chooses what every job checks; and prepare gives the commit
  # they check. So a change to
  # any job not listed here, or to ci.yml outside its jobs, runs every
  # check in CI (#ci_reason).
  CI_JOBS = {
    "options" => %w[option_sets],
    "precompiled" => %w[precompiled],
    "package" => [],
    "release" => [],
    "rubygems" => [],
    "ci" => [],
  }.freeze

  # The scripts that only ci.yml's jobs run, a change to which runs every
  # check in CI and, in the hook, only those every push runs (#ci_reason).
  CI_SCRIPTS = %r{\A\.github/scripts/[^/]+\z}

  # The files in tasks/ that hold the tasks only CI's jobs run, gate:since,
  # gate:option_sets, and gate:macos, a change to which runs every check in
  # CI and, in the hook, only those every push runs (#ci_reason). The hook's
  # rake loads each, so a fault in loading one fails there.
  CI_TASK_FILES = %w[tasks/ci.rake].freeze

  # The checks a change to each exception file at the root reaches, which
  # then run for every gem: those with a task that loads the file. A task
  # every push runs whole needs no entry: the ban on Clippy allows is the
  # only task that loads clippy_exceptions.rb, and the ban on +untyped+ is
  # one of two that load rbs_exceptions.rb, beside the RBS parity check.
  EXCEPTION_FILES = {
    "clippy_exceptions.rb" => [],
    "rbs_exceptions.rb" => %w[lint:rbs],
  }.freeze

  # git's ignore rules at the root, with the checks that read them, which
  # then run for every gem: the packaging check asks git which files under
  # a gem's packaged paths are untracked. The tasks every push runs need no
  # entry: REUSE skips the files git ignores. Nothing else a check runs, and
  # no gem's code, asks git about an untracked or ignored file, since
  # everything else lists files with git ls-files, which an ignore rule
  # leaves alone for a tracked file.
  IGNORE_FILES = {
    ".gitignore" => %w[package:check],
  }.freeze

  # The gems Gemfile.lock locks that only the lint tools load, with the
  # checks that run those tools, which then run for every gem (RuboCop on
  # every file). Each is a dependency of RuboCop's or Steep's alone, no
  # default gem of Ruby's, and nothing the Rakefile loads or a gem's code
  # or tests require. A locked
  # gem not listed reaches every check: every gem's build, tests, or the
  # rake that runs them can load it.
  TOOL_GEMS = {
    "rubocop" => %w[rubocop],
    "rubocop-ast" => %w[rubocop],
    "lint_roller" => %w[rubocop],
    "parallel" => %w[rubocop],
    "regexp_parser" => %w[rubocop],
    "ruby-progressbar" => %w[rubocop],
    "parser" => %w[rubocop steep],
    "ast" => %w[rubocop steep],
    "racc" => %w[rubocop steep],
    "rainbow" => %w[rubocop steep],
    "language_server-protocol" => %w[rubocop steep],
    "unicode-display_width" => %w[rubocop steep],
    "unicode-emoji" => %w[rubocop steep],
    "steep" => %w[steep],
    "concurrent-ruby" => %w[steep],
    "csv" => %w[steep],
    "listen" => %w[steep],
    "rb-fsevent" => %w[steep],
    "rb-inotify" => %w[steep],
    "ffi" => %w[steep],
    "terminal-table" => %w[steep],
  }.freeze

  # The commit where the work in the repository at +chdir+ left the trunk it
  # last fetched, or +nil+ where there is none, as in a clone without
  # +origin+.
  def self.trunk_base(chdir: Dir.pwd)
    commit, status = Open3.capture2("git", "merge-base", "HEAD", "origin/trunk", chdir:, err: File::NULL)
    commit.strip if status.success?
  end

  # The paths that changed between +base+ and the checkout at +chdir+, as an
  # Impact on +gems+: what is committed since, what isn't yet, and each new file
  # that git doesn't ignore.
  def self.of_checkout(base, gems:, chdir: Dir.pwd)
    between(base, gems:, head: nil, chdir:)
  end

  # The paths that changed between +base+ and +head+, or the checkout where
  # +head+ is +nil+, in the repository at +chdir+, as an Impact on +gems+. With
  # no base, a base that is not a commit there, or one +head+ does not descend
  # from, the diff cannot show everything the push changes, so the Impact runs
  # every check.
  def self.between(base, gems:, head: "HEAD", chdir: Dir.pwd)
    return new(paths: [], gems:, reason: "the push replaces no commit on the remote") if base.to_s.empty?

    short = base[0, 12]
    _, found = Open3.capture2e("git", "rev-parse", "--verify", "--quiet", "#{base}^{commit}", chdir:)
    return new(paths: [], gems:, reason: "#{short}, which the push replaces, is not a commit here") unless found.success?

    _, descends = Open3.capture2e("git", "merge-base", "--is-ancestor", base, head || "HEAD", chdir:)
    return new(paths: [], gems:, reason: "#{head || 'the checkout'} does not build on #{short}, which the push replaces") unless descends.success?

    listed, status = Open3.capture2e("git", "diff", "--name-only", "--no-renames", "-z", base, *head, chdir:)
    raise "git diff #{base} #{head} failed: #{listed}" unless status.success?

    paths = listed.split("\0")
    paths |= new_files(chdir:) unless head
    texts = (paths & COMPARED).to_h { |path| [path, [base, head].map { |commit| show(commit, path, chdir:) }] }
    new(paths:, gems:, base:, texts:)
  end

  # The paths that changed since each gem's own base, as an Impact on
  # +gems+, for CI's run on trunk (docs/contributors/design/gate.md, "What
  # a trunk run checks"). +bases+ maps a gem's short name to its base. Each
  # gem gets the checks the diff from its own base gives it, and a gem
  # with no base gets every check. A check the diff from any base runs for
  # every gem runs for every gem, and every check runs only when each
  # gem's diff runs every check.
  def self.since(bases, gems:, head: "HEAD", chdir: Dir.pwd)
    parts = gems.group_by { |gem| bases[gem.short_name] }.map do |base, members|
      part = base ? between(base, gems:, head:, chdir:).in_ci : new(paths: [], gems:, reason: "#{members.map(&:short_name).join(' and ')} had no base")
      [part, members]
    end
    return parts.first.first if parts.all? { |part, _| part.full? }

    new(paths: [], gems:, parts:)
  end

  # +bases+, a gem's short name to its base as Impact.since takes them, in
  # one argument a rake task takes: <tt>url=SHA kdl=SHA</tt>. A comma would
  # split it into two.
  def self.bases_argument(bases)
    bases.map { |name, base| "#{name}=#{base}" }.join(" ")
  end

  # The Impact a gate task's argument names: one commit, the base
  # Impact.of_checkout takes, or each gem's own base, as
  # Impact.bases_argument writes them. With neither, every check runs.
  def self.for(argument, gems:, head: "HEAD", chdir: Dir.pwd)
    text = argument.to_s.strip
    return new(paths: [], gems:, reason: "no gem has a base") if text.empty?
    return of_checkout(text, gems:, chdir:) unless text.include?("=")

    since(text.split.to_h { |pair| pair.split("=", 2) }, gems:, head:, chdir:)
  end

  # The files that git neither tracks nor ignores.
  def self.new_files(chdir:)
    listed, status = Open3.capture2("git", "ls-files", "--others", "--exclude-standard", "-z", chdir:)
    raise "git ls-files failed" unless status.success?

    listed.split("\0")
  end

  # The text of +path+ at +commit+, or in the checkout for +nil+, or +nil+ where
  # it has none.
  def self.show(commit, path, chdir:)
    unless commit
      file = File.join(chdir, path)
      return File.file?(file) ? File.read(file) : nil
    end

    text, status = Open3.capture2("git", "show", "#{commit}:#{path}", chdir:, err: File::NULL)
    text if status.success?
  end

  # The paths changed, relative to the repository.
  attr_reader :paths

  # Why every check runs, or +nil+ when the gate selects gems.
  attr_reader :reason

  # Why CI runs every check for a change the gate the hook runs leaves
  # to it, a change to what only CI runs, or +nil+.
  attr_reader :ci_reason

  # [paths] The changed paths, relative to the repository, as git names
  #   them.
  # [gems] Every gem, in the gate's order; each has a +short_name+, a
  #   +name+, and a +dir+.
  # [reason] Why every check runs, whatever the paths, if it does.
  # [base] The commit the paths changed since, for #description.
  # [texts] The text before and after the change of each path in COMPARED
  #   that the paths include, by path; +nil+ for a side that has none.
  # [parts] For Impact.since: pairs of an Impact from one base and the
  #   gems whose base it is, which this one is made of in place of +paths+.
  def initialize(paths:, gems:, reason: nil, base: nil, texts: {}, parts: nil)
    @paths = paths
    @all = gems
    @base = base
    @merged = !parts.nil?
    @selected = []
    @own = []
    @whole = []
    @precompiled = false
    @option_sets = false
    @signatures = false
    @ci_reason = nil
    @reason = reason || paths.lazy.filter_map { |path| sort(path, texts[path]) }.first
    parts&.each { |part, members| absorb(part, members) }
  end

  # Whether the gate runs every check.
  def full?
    !reason.nil?
  end

  # This Impact as CI's run takes it: one that runs every check, for
  # #ci_reason, when it has one.
  def in_ci
    ci_reason ? self.class.new(paths:, gems: @all, base: @base, reason: ci_reason) : self
  end

  # Whether +check+ runs for every gem, and RuboCop on every file.
  def whole?(check)
    full? || @whole.include?(check)
  end

  # The gems whose own files, or own line in Gemfile.lock, the change
  # touches, and those that need a gem whose code it touches, directly or
  # through another gem they need, which the gate's order lists before
  # them; the gate runs every check for each.
  def gems
    chosen = @selected.map(&:short_name)
    @all.select do |gem|
      dependent = gem.needs.intersect?(chosen)
      chosen << gem.short_name if dependent
      dependent || @selected.include?(gem) || @own.include?(gem)
    end
  end

  # The gems whose folders the change touches, in the gate's order,
  # whether the gate runs every check or not; the pre-push gate checks
  # their option sets.
  def changed_gems
    @all.select { |gem| paths.grep_v(SITE_SETTINGS).any? { |path| path.start_with?("#{gem.dir}/") } }
  end

  # The gems the gate runs every check for: every gem when it runs every
  # check. A CI run on trunk that passes records these as checked.
  def checked_gems
    full? ? @all : gems
  end

  # The gems whose option sets CI checks beside the gate: those it checks,
  # or every gem when a check an option set's check runs for its gem
  # (OPTION_SET_CHECKS) runs for every gem, or when the job that checks
  # them changed (CI_JOBS).
  def option_set_gems
    (@option_sets || OPTION_SET_CHECKS.any? { |check| whole?(check) }) ? @all : gems
  end

  # The gems whose precompiled gems CI builds: those it checks, or every
  # gem when a file only the precompiled builds load (PRECOMPILED), or the
  # job that builds them (CI_JOBS), changed.
  def precompiled_gems
    (full? || @precompiled) ? @all : gems
  end

  # The gems whose tests the gate runs: every gem when the tests run
  # whole.
  def tested_gems
    whole?("test") ? @all : gems
  end

  # The tasks the gate runs, in order: gate:every_gem, the whole gate, or each
  # check, cut to the gems it runs for, or whole by the task that
  # gate:every_gem names, which checks every gem in one run (one Steep, say, not one
  # for each gem, each loading the core signatures again).
  def tasks
    full? ? %w[gate:every_gem] : CHECKS.flat_map { |check, templates| expand(check, templates) }.uniq
  end

  # The tasks a part of the gate runs, in the gate's order, for CI's
  # gate jobs that take the gems between them (gate.md, "Parts of the
  # gate"): each check's task for each of +gems+ the check runs for, which
  # is every one of them where the check runs whole, the tasks that read
  # the whole repository once, in the part that +repository+ gives. A full
  # impact runs every check, so it gives each gem every task. The parts of
  # one impact, taken over every gem, run what #tasks runs, none twice, but
  # on a +platform+ other than Linux, which leaves out SAME_EVERYWHERE, and
  # runs DOCUMENTS only for the gems that document something there alone.
  def tasks_for(gems, repository:, platform: FerroGem.host_platform)
    left_out = (platform == "linux") ? [] : SAME_EVERYWHERE
    CHECKS.flat_map do |check, templates|
      chosen = (full? || whole?(check)) ? gems : self.gems & gems
      (templates - left_out).flat_map do |name|
        if name.include?("%s") then finding(name, chosen, platform).map { |gem| format(name, gem.short_name) }
        elsif TOGETHER.include?(name) then (repository && together?(check)) ? [name] : []
        elsif repository then [name]
        else []
        end
      end
    end.uniq
  end

  # RuboCop's arguments for what the change can give another verdict under
  # +root+: the changed files that exist, and the folder of each changed
  # configuration. They are limited to the files a whole run inspects; none
  # when there is nothing to inspect, since RuboCop with no paths inspects
  # every file.
  def rubocop_arguments(root = Dir.pwd)
    targets = paths.filter_map { |path| rubocop_target(path, root) }.uniq
    targets.empty? ? [] : ["--force-exclusion", "--only-recognized-file-types", *targets]
  end

  # One line that says what the gate runs, and why.
  def description
    return "every check, since #{reason}" if full?

    since = if @merged then " since each gem's base" elsif @base then " since #{@base[0, 12]}" else "" end
    checked = gems.empty? ? "no gem" : gems.map(&:short_name).join(" and ")
    whole = @whole.empty? ? "" : ", #{@whole.join(' and ')} for every gem"
    ci = ci_reason ? "; CI runs every check, since #{ci_reason}" : ""
    "the checks of #{checked}#{whole}, and the repository's, for #{paths.size} file(s) changed#{since}#{ci}"
  end

  # The checks the change runs for every gem, beyond those it selects.
  protected attr_reader :whole

  # The gems whose code the change touches: their files beyond OWN_FILES,
  # or their line in Gemfile.lock.
  protected attr_reader :selected

  # Whether a file only CI's precompiled builds load changed.
  protected def precompiled?
    @precompiled
  end

  # Whether the job that checks the option sets changed.
  protected def option_sets?
    @option_sets
  end

  # Whether a gem's signatures changed, or the entry in FERRO_GEMS that
  # says which of them RBS reads.
  protected def signatures?
    @signatures
  end

  # Whether the tasks of TOGETHER in +check+ run.
  private def together?(check)
    whole?(check) || @signatures
  end

  # Takes in +part+, an Impact on every gem, for +members+ alone
  # (Impact.since): the members it checks, all of them when it runs every
  # check, and RuboCop on every file then, since what changed can change
  # any file's verdict; and the checks it runs for every gem.
  private def absorb(part, members)
    @paths |= part.paths
    @signatures ||= part.full? || part.signatures?
    if part.full?
      @selected |= members
      @whole |= %w[rubocop]
    else
      @selected |= part.selected & members
      @own |= part.gems & members
      @whole |= part.whole
      @precompiled ||= part.precompiled?
      @option_sets ||= part.option_sets?
    end
  end

  # Sorts +path+ into the gems and checks it reaches, and answers why it
  # runs every check, or +nil+ if it does not.
  private def sort(path, texts)
    gem = @all.find { |each| path.start_with?("#{each.dir}/") } unless SITE_SETTINGS.match?(path)
    if gem
      @signatures ||= path.start_with?("#{gem.dir}/sig/")
      own = OWN_FILES.any? { |pattern| pattern.match?(path.delete_prefix("#{gem.dir}/")) }
      (own ? @own : @selected) << gem
      nil
    elsif path == GemList::PATH
      sort_gem_list(texts)
    elsif path == Gemfile::PATH
      sort_gemfile(texts)
    elsif path == Workflow::PATH
      sort_workflow(texts)
    elsif TASK_FILES.key?(path)
      @whole |= TASK_FILES.fetch(path)
      @precompiled ||= PRECOMPILED.include?(path)
      nil
    elsif EXCEPTION_FILES.key?(path)
      @whole |= EXCEPTION_FILES.fetch(path)
      nil
    elsif IGNORE_FILES.key?(path)
      @whole |= IGNORE_FILES.fetch(path)
      nil
    elsif path == Lockfile::PATH
      sort_lockfile(texts)
    elsif CI_SCRIPTS.match?(path) || CI_TASK_FILES.include?(path)
      @ci_reason ||= "#{path} changed, which CI's jobs run"
      nil
    elsif REPOSITORY_ONLY.none? { |pattern| pattern.match?(path) }
      "#{path} changed, and it is in no gem's folder"
    end
  end

  # Sorts each gem whose lines in Gemfile.lock changed: one of these gems,
  # a lint tool's (TOOL_GEMS), or one every check can load.
  private def sort_lockfile(texts)
    before, after = texts
    return "#{Lockfile::PATH} changed, and the push's diff gives no text to compare" unless before && after

    names = Lockfile.new(before).changed(Lockfile.new(after))
    return "#{Lockfile::PATH} changed beyond the gems it locks" if names.include?(nil)

    names.each do |name|
      gem = @all.find { |each| each.name == name }
      if gem
        @selected << gem
      elsif TOOL_GEMS.key?(name)
        @whole |= TOOL_GEMS.fetch(name)
      else
        return "#{Lockfile::PATH} changes #{name}, which every check can load"
      end
    end
    nil
  end

  # Sorts each gem whose gemspec line in Gemfile changed, which then gets
  # its checks: Bundler loads the gemspec in that folder for the bundle.
  private def sort_gemfile(texts)
    before, after = texts
    return "#{Gemfile::PATH} changed, and the push's diff gives no text to compare" unless before && after

    folders = Gemfile.new(before).changed(Gemfile.new(after))
    return "#{Gemfile::PATH} changed beyond the gemspecs it takes" if folders.include?(nil)

    folders.each do |folder|
      gem = @all.find { |each| each.dir == folder }
      return "#{Gemfile::PATH} changes the line for #{folder}, which holds no gem" unless gem

      @selected << gem
    end
    nil
  end

  # Sorts each gem whose FerroGem in FERRO_GEMS changed or was added, which
  # then gets its checks, as do the gems that need it, since its entry says
  # what they copy from it.
  private def sort_gem_list(texts)
    before, after = texts
    return "#{GemList::PATH} changed, and the push's diff gives no text to compare" unless before && after

    names = GemList.new(before).changed(GemList.new(after))
    return "#{GemList::PATH} changed beyond its list of gems" if names.include?(nil)

    names.each do |name|
      gem = @all.find { |each| each.short_name == name }
      return "#{GemList::PATH} changes #{name}, which is not a gem here" unless gem

      @signatures = true
      @selected << gem
    end
    nil
  end

  # Sorts a change to ci.yml: every check when it changes the step the
  # hook reads (Workflow::HOOK_STEP), and otherwise each job that changed
  # by the CI work it reaches (CI_JOBS).
  private def sort_workflow(texts)
    before, after = texts&.map { |text| text && Workflow.new(text) }
    return "#{Workflow::PATH} changed, and the push's diff gives no text to compare" unless before && after
    return "#{Workflow::PATH} changed, and is no workflow YAML can read" unless before.readable? && after.readable?
    return "#{Workflow::PATH} changes its step #{Workflow::HOOK_STEP}, whose packages the hook brings" unless before.hook_steps == after.hook_steps

    @ci_reason ||= sort_jobs(before.changed(after))
    nil
  end

  # Sorts each of +jobs+, the names of the jobs of ci.yml that changed, by
  # the CI work it reaches (CI_JOBS), and answers why CI runs every check
  # for them, or +nil+ if it does not; +nil+ among them stands for the
  # rest of the file.
  private def sort_jobs(jobs)
    return "#{Workflow::PATH} changed beyond its jobs" if jobs.include?(nil)

    jobs.each do |job|
      reach = CI_JOBS[job]
      return "#{Workflow::PATH} changes its job #{job}, which runs or chooses the gate's checks" unless reach

      @precompiled ||= reach.include?("precompiled")
      @option_sets ||= reach.include?("option_sets")
    end
    nil
  end

  # What RuboCop inspects under +root+ for the changed +path+, if anything.
  # A configuration applies to the files below its folder, changed or not.
  private def rubocop_target(path, root)
    if File.basename(path) == ".rubocop.yml"
      folder = File.dirname(path)
      folder if File.directory?(File.join(root, folder))
    elsif File.file?(File.join(root, path))
      path
    end
  end

  # The gems of +gems+ for which the check +name+ can find something on
  # +platform+ that it can't find on Linux (DOCUMENTS), all of them for any
  # other check.
  private def finding(name, gems, platform)
    return gems if platform == "linux" || !DOCUMENTS.include?(name)

    gems.select { |gem| gem.documented_alone_on?(platform) }
  end

  private def expand(check, templates)
    return [check] if whole?(check)

    templates.flat_map do |name|
      if name.include?("%s") then gems.map { |gem| format(name, gem.short_name) }
      else (TOGETHER.include?(name) && !together?(check)) ? [] : [name]
      end
    end.uniq
  end

  # Gemfile.lock's lines, each under the gem it locks or under the part of
  # the file it is in, so that two versions of the file compare gem by gem.
  class Lockfile
    # Where Bundler writes the lock, relative to the repository.
    PATH = "Gemfile.lock"

    # The sections whose entries lock gems, one indented line a gem, with
    # that gem's dependencies indented below it.
    SPECS = { "GEM" => "    ", "PATH" => "    ", "CHECKSUMS" => "  " }.freeze

    # [text] The file's text. A PATH section that takes one of these gems
    #   from its folder, <tt>gems/<short name></tt>, is that gem's, its
    #   remote and the blank line after it too.
    def initialize(text)
      @entries = Hash.new { |hash, key| hash[key] = [] }
      text.each_line(chomp: true).slice_before { |line| !line.start_with?(" ") && !line.empty? }.each do |lines|
        section = lines.first
        owner = path_owner(lines) if section == "PATH"
        next @entries[[section, owner]].concat(lines) if owner

        name = nil
        lines.each do |line|
          name = entry(section, line, name)
          @entries[[section, name]] << line
        end
      end
    end

    # The names of the gems whose lines differ in +other+, and +nil+ among
    # them when anything else in the file does.
    def changed(other)
      (keys | other.keys).reject { |key| lines(key) == other.lines(key) }.map(&:last).uniq
    end

    # The lines under +key+: a section and a gem's name, or +nil+.
    def lines(key)
      @entries.fetch(key, [])
    end

    # Every section and gem with lines.
    def keys
      @entries.keys
    end

    # The gem +line+ is under: one it starts, the one before it for a
    # dependency, one of this repository's that DEPENDENCIES takes from its
    # folder (<tt>ferro-url!</tt>), or +nil+ for a line that locks no gem.
    # The gem a PATH section's +lines+ take from its folder: the gem it
    # locks, when its remote is <tt>gems/<short name></tt>. +nil+ for any
    # other section.
    private def path_owner(lines)
      name = lines.filter_map { |line| line[/\A#{SPECS.fetch('PATH')}(ferro-\S+) \(/, 1] }.first
      name if name && lines.include?("  remote: gems/#{name.delete_prefix('ferro-')}")
    end

    private def entry(section, line, name)
      return line[/\A  (\S+)!\z/, 1] if section == "DEPENDENCIES"

      indent = SPECS[section&.split&.first]
      return nil unless indent
      return name if name && line.start_with?("#{indent}  ")

      line[/\A#{indent}(\S+) \(/, 1]
    end
  end

  # Gemfile's lines, each under the gem whose folder it takes a gemspec
  # from, or under +nil+, so that two versions of the file compare gem by
  # gem.
  class Gemfile
    # Where the bundle's Gemfile is, relative to the repository.
    PATH = "Gemfile"

    # [text] The file's text.
    def initialize(text)
      @entries = text.each_line(chomp: true).group_by { |line| line[/\Agemspec path: "([^"]+)"\s*\z/, 1] }
    end

    # The folders whose gemspec lines differ in +other+, and +nil+ among
    # them when any other line does.
    def changed(other)
      (keys | other.keys).reject { |key| lines(key) == other.lines(key) }
    end

    # The lines that take the gemspec in +folder+, or every other line
    # for +nil+.
    def lines(folder)
      @entries.fetch(folder, [])
    end

    # Every folder with a line, and +nil+ when there are others.
    def keys
      @entries.keys
    end
  end

  # tasks/ferro_gems.rb split into each FerroGem.new in FERRO_GEMS, by its
  # short name, and the rest of the file, so that two versions compare gem
  # by gem. A gem's text runs from the line its FerroGem.new starts on to
  # the line the next one starts on, so the heredocs after its arguments
  # are its own, and a gem's text doesn't depend on whether another follows.
  class GemList
    # Where the list of gems is, relative to the repository.
    PATH = "tasks/ferro_gems.rb"

    # The short names, in the list's order; +nil+ for an entry whose short
    # name is no string literal.
    attr_reader :names

    # [text] The file's text.
    def initialize(text)
      array = list(text)
      @names = []
      @gems = {}
      @rest = text
      return unless array

      bytes = text.b
      starts = [*array.elements, array.closing_loc].map { |each| line_start(bytes, each.start_offset) }
      array.elements.zip(starts, starts.drop(1)) do |element, from, to|
        # Two entries that start on one line have no text apart.
        @names << ((from < to) ? short_name(element) : nil)
        @gems[@names.last] = bytes[from...to]
      end
      @rest = bytes[0...(starts.first)] + bytes[(starts.last)..]
    end

    # The short names of the gems whose text differs in +other+, which
    # includes those +other+ adds, and +nil+ among them when anything else
    # differs: the rest of the file, a gem +other+ drops, the order of the
    # gems both hold, or an entry whose short name can't be read.
    def changed(other)
      changed = other.names.reject { |name| gem(name) == other.gem(name) }
      (readable? && other.readable? && rest == other.rest && (names - other.names).empty? &&
        names == other.names & names) ? changed : [*changed, nil]
    end

    # The text of the gem named +name+, or +nil+.
    def gem(name)
      @gems[name]
    end

    # The file without the list's entries.
    protected attr_reader :rest

    # Whether each entry has a short name of its own.
    protected def readable?
      !names.include?(nil) && names.uniq == names
    end

    # The array FERRO_GEMS is set to, or +nil+ if the file sets it to
    # something else.
    private def list(text)
      write = Prism.parse(text).value.statements.body.find { |node| node.is_a?(Prism::ConstantWriteNode) && node.name == :FERRO_GEMS }
      array = write&.value
      array = array.receiver if array.is_a?(Prism::CallNode) && array.name == :freeze
      array if array.is_a?(Prism::ArrayNode)
    end

    # The byte offset in +bytes+ of the line that holds +offset+.
    private def line_start(bytes, offset)
      offset.zero? ? 0 : (bytes.rindex("\n", offset - 1) || -1) + 1
    end

    private def short_name(element)
      return nil unless element.is_a?(Prism::CallNode) && element.name == :new

      pair = element.arguments&.arguments&.grep(Prism::KeywordHashNode)&.first&.elements&.find do |each|
        each.is_a?(Prism::AssocNode) && each.key.is_a?(Prism::SymbolNode) && each.key.unescaped == "short_name"
      end
      pair.value.unescaped if pair&.value.is_a?(Prism::StringNode)
    end
  end

  # ci.yml's jobs, each as YAML reads it, and the rest of the file, so that
  # two versions compare job by job, and a change to its comments alone
  # changes neither.
  class Workflow
    # Where CI's workflow is, relative to the repository.
    PATH = ".github/workflows/ci.yml"

    # The step whose packages the hook brings on Linux (LinuxEnv::STEP),
    # the one part of the file the gate the hook runs reads.
    HOOK_STEP = "Install display servers"

    # [text] The file's text.
    def initialize(text)
      @tree = begin
        YAML.safe_load(text, aliases: true)
      rescue Psych::Exception
        nil
      end
    end

    # The names of the jobs that differ in +other+, which includes those
    # +other+ adds or drops, and +nil+ among them when anything outside the
    # jobs differs, or when either text isn't a workflow YAML can read.
    def changed(other)
      return [nil] unless readable? && other.readable?

      changed = (jobs.keys | other.jobs.keys).reject { |name| jobs[name] == other.jobs[name] }
      (rest == other.rest) ? changed : [*changed, nil]
    end

    # Each step named HOOK_STEP, in the order of the jobs that hold it.
    def hook_steps
      jobs.values.flat_map { |job| (job.is_a?(Hash) && job["steps"].is_a?(Array)) ? job["steps"] : [] }
        .select { |step| step.is_a?(Hash) && step["name"] == HOOK_STEP }
    end

    # Whether the text is a workflow with jobs.
    def readable?
      @tree.is_a?(Hash) && @tree["jobs"].is_a?(Hash)
    end

    # Each job, by its name.
    protected def jobs
      @tree.fetch("jobs")
    end

    # The file without its jobs.
    protected def rest
      @tree.except("jobs")
    end
  end

  # The files whose texts before and after a change Impact compares, to
  # find the gems whose own parts of them changed, and the jobs of ci.yml.
  COMPARED = [Lockfile::PATH, Gemfile::PATH, GemList::PATH, Workflow::PATH].freeze
end
