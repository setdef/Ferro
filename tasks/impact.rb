# frozen_string_literal: true

require "open3"

# What a push can affect, from the files it changes, and so which of the
# gate's checks the pre-push hook runs (docs/contributors/design/gate.md,
# "What a push can affect"), and which of them, and of CI's other work for
# each gem, a CI run on trunk runs (Impact.since; "What a trunk run
# checks").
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
# (EXCEPTION_FILES). The documents, the tooling's tests, and a workflow
# CI does not run reach only the checks every push runs (REPOSITORY_ONLY).
# The rest of the tooling, the bundle, the pins, and CI are what every
# check runs on, so a change to any of them, or to a path no rule here
# names, runs every check.
#
# CI's run on trunk makes the same choice for each gem from that gem's own
# base, the newest commit on which CI checked it and passed, and a
# scheduled run checks every gem, so what the hook leaves out is checked
# after the push, on a commit that already landed.
class Impact
  # Each check the gate runs, in its order, by the task the Rakefile's
  # default task names, with the tasks that stand in for it when the gate
  # checks only some gems: a name with <tt>%s</tt> once for each selected
  # gem's short name, and any other name once, since it reads the whole
  # repository. The Rakefile builds the gate from these keys, so a check
  # added to the gate is split by gem here or run whole, never dropped.
  CHECKS = {
    "compile:strict" => %w[compile:strict:%s],
    "test" => %w[test:tooling test:%s],
    "rubocop" => %w[rubocop:changed],
    "steep" => %w[steep:%s steep:no_untyped],
    "lint:rbs" => %w[steep:no_untyped rbs:validate:%s rbs:parity:%s],
    "rdoc:check" => %w[rdoc:check],
    "docs:placement" => %w[docs:placement:%s],
    "docs:visibility" => %w[docs:visibility:%s],
    "docs:pages" => %w[docs:pages:%s],
    "reuse:lint" => %w[reuse:lint],
    "lint:rust" => %w[rust:%s rust:no_allows],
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

  # The tasks every push runs, whichever gems it changes.
  WHOLE = CHECKS.values.flatten.uniq.grep_v(/%s/).freeze

  # The tasks of WHOLE that each part of the gate runs a shard of
  # (TestShard), rather than one part running them whole: the tooling's
  # tests, which take longer than any gem's checks, 13 minutes on a Windows
  # runner (docs/contributors/design/gate.md, "Parts of the gate").
  SHARDED = %w[test:tooling].freeze

  # Paths that only the repository's checks read, the tasks every push runs
  # (WHOLE), so a change to one selects no gem: the documents, the agents'
  # skills, Cutter's settings, which only Cutter's jobs in CI read besides,
  # the tooling's tests, which only test:tooling runs, and the crate watch,
  # which GitHub runs apart from CI. TestGateAffected holds the last two to
  # that.
  REPOSITORY_ONLY = [
    %r{\Adocs/},
    %r{\A\.agents/},
    %r{\A\.claude/},
    /\A(?:README|AGENTS|CLAUDE|CONTRIBUTING|SECURITY)\.md\z/,
    %r{\A\.config/cutter\.yml\z},
    # Only Ruby files: any other file there runs every check.
    %r{\Atest/.*\.rb\z},
    # ci.yml is not here: CI runs every check by it, and on Linux the hook
    # runs the gate through bin/linux-env, which brings the packages ci.yml
    # lists.
    %r{\A\.github/workflows/crate-watch\.yml\z},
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
  # TestGateAffected holds the tests and documents to that.
  OWN_FILES = [
    %r{\Adocs/},
    %r{\Atest/},
    /\AREADME\.rdoc\z/,
    /\ACHANGELOG\.md\z/,
  ].freeze

  # The checks a change to each file in tasks/ reaches, which then run for
  # every gem: those whose tasks are defined in the file, or call code
  # defined there. The checks every push runs whole are left out.
  # TestGateAffected derives each file's checks from the Rakefile and fails
  # when this lists fewer, and fails when a file in tasks/ is neither here
  # nor in SHARED_TASK_FILES.
  TASK_FILES = {
    "tasks/cargo_output.rb" => %w[compile:strict test lint:rbs docs:visibility docs:pages lint:rust package:check],
    "tasks/changelog.rb" => [],
    "tasks/class_lookups.rb" => %w[test],
    "tasks/codes.rake" => [],
    "tasks/crate_watch.rb" => [],
    "tasks/data_members.rb" => %w[test],
    "tasks/compile.rake" => %w[compile:strict test lint:rbs docs:visibility docs:pages package:check],
    "tasks/ferro_extension_task.rb" => %w[compile:strict test lint:rbs docs:visibility docs:pages package:check],
    "tasks/desktop.rb" => %w[test],
    "tasks/doc_entries.rb" => %w[docs:placement docs:visibility docs:pages],
    "tasks/doc_pages.rb" => %w[docs:placement docs:visibility docs:pages],
    "tasks/doc_placement.rb" => %w[docs:placement docs:visibility docs:pages],
    "tasks/doc_visibility.rb" => %w[docs:placement docs:visibility docs:pages],
    "tasks/docs.rake" => %w[docs:placement docs:visibility docs:pages],
    "tasks/gem_rdoc.rb" => %w[docs:placement docs:visibility docs:pages],
    "tasks/gem_version.rb" => [],
    "tasks/keyboard_types_codes.rb" => [],
    "tasks/tao_keyboard.rb" => [],
    "tasks/late_tests.rb" => %w[test],
    "tasks/macos_checks.rb" => %w[test],
    "tasks/lint.rake" => %w[rubocop rdoc:check],
    "tasks/lint.rb" => %w[test steep lint:rbs lint:rust package:check],
    "tasks/memory_limit.rb" => %w[test],
    "tasks/memory_tmpdir.rb" => %w[test],
    "tasks/needed_releases.rb" => [],
    "tasks/package.rake" => %w[package:check],
    "tasks/package_check.rb" => %w[package:check],
    "tasks/pin_check.rb" => [],
    "tasks/pins.rake" => [],
    "tasks/platform_gem.rb" => [],
    "tasks/precompiled.rake" => [],
    "tasks/precompiled_rubies.rb" => [],
    "tasks/rbs.rake" => %w[steep lint:rbs],
    "tasks/rbs_parity.rb" => %w[steep lint:rbs],
    "tasks/release.rb" => [],
    "tasks/releases.rake" => [],
    "tasks/ruby_objects_on_heap.rb" => %w[test lint:rust package:check],
    "tasks/rust.rake" => %w[test lint:rust package:check],
    "tasks/steep_output.rb" => %w[steep lint:rbs],
    "tasks/termination.rb" => %w[test],
    "tasks/test.rake" => %w[test],
    "tasks/test_command.rb" => %w[test],
    "tasks/test_shard.rb" => %w[test],
    "tasks/test_watchdog.rb" => %w[test],
    "tasks/test_watchdog_guard.rb" => %w[test],
    "tasks/version_files.rb" => [],
    "tasks/windows_imports.rb" => [],
  }.freeze

  # The files in tasks/ a change to which runs every check: the ones every
  # check runs on (ferro_gems.rb, and the setup and environment scripts),
  # the ones that choose what the gate and CI run and how (impact.rb,
  # gate.rake, and the code they call to run checks beside each other, to
  # split them into parts, to check option sets, and to find each gem's
  # base), and the list of Rubies the precompiled builds compile, which
  # they read without a require that PRECOMPILED follows.
  SHARED_TASK_FILES = %w[
    tasks/beside.rb
    tasks/checked_runs.rb
    tasks/clang_headers.rb
    tasks/ferro_gems.rb
    tasks/gate.rake
    tasks/gate_part.rb
    tasks/impact.rb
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
  # TestImpact derives the list from the requires and fails when it
  # differs.
  PRECOMPILED = %w[
    tasks/cargo_output.rb
    tasks/package_check.rb
    tasks/platform_gem.rb
    tasks/precompiled.rake
    tasks/precompiled_rubies.rb
    tasks/windows_imports.rb
  ].freeze

  # The checks whose tasks an option set's check runs for its gem
  # (OptionSetCheck::CORE and DESKTOP): a change that runs one of them for
  # every gem has CI check every gem's option sets (#option_set_gems).
  OPTION_SET_CHECKS = %w[test steep lint:rbs].freeze

  # The checks a change to each exception file at the root reaches, which
  # then run for every gem: those with a task that loads the file. A task
  # every push runs whole needs no entry: the ban on Clippy allows is the
  # only task that loads clippy_exceptions.rb, and the ban on +untyped+ is
  # one of two that load rbs_exceptions.rb, beside the RBS parity check.
  # TestGateAffected derives each file's checks from the Rakefile and fails
  # when this lists fewer.
  EXCEPTION_FILES = {
    "clippy_exceptions.rb" => [],
    "rbs_exceptions.rb" => %w[lint:rbs],
  }.freeze

  # The gems Gemfile.lock locks that only the lint tools load, with the
  # checks that run those tools, which then run for every gem (RuboCop on
  # every file). Each is a dependency of RuboCop's or Steep's alone, no
  # default gem of Ruby's, and nothing the Rakefile loads or a gem's code
  # or tests require; TestGateAffected holds the list to that. A locked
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

  # The paths that changed between +base+ and +head+ in the repository at
  # +chdir+, as an Impact on +gems+. With no base, a base that is not a
  # commit there, or one +head+ does not descend from, the diff cannot
  # show everything the push changes, so the Impact runs every check.
  def self.between(base, gems:, head: "HEAD", chdir: Dir.pwd)
    return new(paths: [], gems:, reason: "the push replaces no commit on the remote") if base.to_s.empty?

    short = base[0, 12]
    _, found = Open3.capture2e("git", "rev-parse", "--verify", "--quiet", "#{base}^{commit}", chdir:)
    return new(paths: [], gems:, reason: "#{short}, which the push replaces, is not a commit here") unless found.success?

    _, descends = Open3.capture2e("git", "merge-base", "--is-ancestor", base, head, chdir:)
    return new(paths: [], gems:, reason: "#{head} does not build on #{short}, which the push replaces") unless descends.success?

    listed, status = Open3.capture2e("git", "diff", "--name-only", "--no-renames", "-z", base, head, chdir:)
    raise "git diff #{base} #{head} failed: #{listed}" unless status.success?

    paths = listed.split("\0")
    lockfiles = [base, head].map { |commit| show(commit, Lockfile::PATH, chdir:) } if paths.include?(Lockfile::PATH)
    new(paths:, gems:, base:, lockfiles:)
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
      part = base ? between(base, gems:, head:, chdir:) : new(paths: [], gems:, reason: "#{members.map(&:short_name).join(' and ')} had no base")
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
  # Impact.between takes, or each gem's own base, as
  # Impact.bases_argument writes them. With neither, every check runs.
  def self.for(argument, gems:, head: "HEAD", chdir: Dir.pwd)
    text = argument.to_s.strip
    return new(paths: [], gems:, reason: "no gem has a base") if text.empty?
    return between(text, gems:, head:, chdir:) unless text.include?("=")

    since(text.split.to_h { |pair| pair.split("=", 2) }, gems:, head:, chdir:)
  end

  # The text of +path+ at +commit+, or +nil+ where it has none.
  def self.show(commit, path, chdir:)
    text, status = Open3.capture2("git", "show", "#{commit}:#{path}", chdir:, err: File::NULL)
    text if status.success?
  end

  # The paths changed, relative to the repository.
  attr_reader :paths

  # Why every check runs, or +nil+ when the gate selects gems.
  attr_reader :reason

  # [paths] The changed paths, relative to the repository, as git names
  #   them.
  # [gems] Every gem, in the gate's order; each has a +short_name+, a
  #   +name+, and a +dir+.
  # [reason] Why every check runs, whatever the paths, if it does.
  # [base] The commit the paths changed since, for #description.
  # [lockfiles] Gemfile.lock's text before and after the change, when the
  #   paths include it; +nil+ for a side that has none.
  # [parts] For Impact.since: pairs of an Impact from one base and the
  #   gems whose base it is, which this one is made of in place of +paths+.
  def initialize(paths:, gems:, reason: nil, base: nil, lockfiles: nil, parts: nil)
    @paths = paths
    @all = gems
    @base = base
    @merged = !parts.nil?
    @selected = []
    @own = []
    @whole = []
    @precompiled = false
    @reason = reason || paths.lazy.filter_map { |path| sort(path, lockfiles) }.first
    parts&.each { |part, members| absorb(part, members) }
  end

  # Whether the gate runs every check.
  def full?
    !reason.nil?
  end

  # Whether +check+ runs for every gem, and RuboCop on every file.
  def whole?(check)
    full? || @whole.include?(check)
  end

  # The gems whose own files, or own line in Gemfile.lock, the change
  # touches, and those that need a gem whose code it touches, in the
  # gate's order; the gate runs every check for each.
  def gems
    chosen = @selected.map(&:short_name)
    @all.select { |gem| @selected.include?(gem) || @own.include?(gem) || gem.needs.intersect?(chosen) }
  end

  # The gems whose folders the change touches, in the gate's order,
  # whether the gate runs every check or not; the pre-push gate checks
  # their option sets.
  def changed_gems
    @all.select { |gem| paths.any? { |path| path.start_with?("#{gem.dir}/") } }
  end

  # The gems the gate runs every check for: every gem when it runs every
  # check. A CI run on trunk that passes records these as checked.
  def checked_gems
    full? ? @all : gems
  end

  # The gems whose option sets CI checks beside the gate: those it checks,
  # or every gem when a check an option set's check runs for its gem
  # (OPTION_SET_CHECKS) runs for every gem.
  def option_set_gems
    (OPTION_SET_CHECKS.any? { |check| whole?(check) }) ? @all : gems
  end

  # The gems whose precompiled gems CI builds: those it checks, or every
  # gem when a file only the precompiled builds load (PRECOMPILED)
  # changed.
  def precompiled_gems
    (full? || @precompiled) ? @all : gems
  end

  # The gems the gate's strict compile builds: every gem when it runs
  # whole.
  def compiled_gems
    whole?("compile:strict") ? @all : gems
  end

  # The gems whose tests the gate runs: every gem when the tests run
  # whole.
  def tested_gems
    whole?("test") ? @all : gems
  end

  # The tasks the gate runs, in order: +default+, the whole gate, or each
  # check, cut to the gems it runs for, or whole by the task the default
  # task names, which checks every gem in one run (one Steep, say, not one
  # for each gem, each loading the core signatures again).
  def tasks
    full? ? %w[default] : CHECKS.flat_map { |check, templates| expand(check, templates) }.uniq
  end

  # The tasks a part of the gate runs, in the gate's order, for CI's
  # gate jobs that take the gems between them (gate.md, "Parts of the
  # gate"): each check's task for each of +gems+ the check runs for, which
  # is every one of them where the check runs whole, the tasks that read
  # the whole repository once, in the part that +repository+ gives, and
  # the SHARDED ones in every part, each to run its shard. A full impact
  # runs every check, so it gives each gem every task. The parts of one
  # impact, taken over every gem, run what #tasks runs, none twice but the
  # SHARDED ones.
  def tasks_for(gems, repository:)
    CHECKS.flat_map do |check, templates|
      chosen = (full? || whole?(check)) ? gems : self.gems & gems
      templates.flat_map do |name|
        if name.include?("%s") then chosen.map { |gem| format(name, gem.short_name) }
        elsif repository || SHARDED.include?(name) then [name]
        else []
        end
      end
    end.uniq
  end

  # The tasks of #tasks that the STATIC checks hold, in order, or those
  # checks whole when the gate runs every check.
  def static_tasks
    CHECKS.slice(*STATIC).flat_map { |check, templates| expand(check, templates) }.uniq
  end

  # The rest of #tasks, in order: every check but the STATIC ones when the
  # gate runs every check.
  def other_tasks
    (full? ? CHECKS.keys : tasks) - static_tasks
  end

  # The tasks that run the tests alone, which is what +rake test+ runs for
  # the whole repository.
  def test_tasks
    full? ? %w[test] : expand("test", CHECKS.fetch("test"))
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
    "the checks of #{checked}#{whole}, and the repository's, for #{paths.size} file(s) changed#{since}"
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

  # Takes in +part+, an Impact on every gem, for +members+ alone
  # (Impact.since): the members it checks, all of them when it runs every
  # check, and RuboCop on every file then, since what changed can change
  # any file's verdict; and the checks it runs for every gem.
  private def absorb(part, members)
    @paths |= part.paths
    if part.full?
      @selected |= members
      @whole |= %w[rubocop]
    else
      @selected |= part.selected & members
      @own |= part.gems & members
      @whole |= part.whole
      @precompiled ||= part.precompiled?
    end
  end

  # Sorts +path+ into the gems and checks it reaches, and answers why it
  # runs every check, or +nil+ if it does not.
  private def sort(path, lockfiles)
    gem = @all.find { |each| path.start_with?("#{each.dir}/") }
    if gem
      return "#{path} is a crate #{gem.dir} vendors, as every gem does" if path.start_with?("#{gem.dir}/vendor/")

      own = OWN_FILES.any? { |pattern| pattern.match?(path.delete_prefix("#{gem.dir}/")) }
      (own ? @own : @selected) << gem
      nil
    elsif TASK_FILES.key?(path)
      @whole |= TASK_FILES.fetch(path)
      @precompiled ||= PRECOMPILED.include?(path)
      nil
    elsif EXCEPTION_FILES.key?(path)
      @whole |= EXCEPTION_FILES.fetch(path)
      nil
    elsif path == Lockfile::PATH
      sort_lockfile(lockfiles)
    elsif REPOSITORY_ONLY.none? { |pattern| pattern.match?(path) }
      "#{path} changed, and it is in no gem's folder"
    end
  end

  # Sorts each gem whose lines in Gemfile.lock changed: one of these gems,
  # a lint tool's (TOOL_GEMS), or one every check can load.
  private def sort_lockfile(lockfiles)
    before, after = lockfiles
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

  private def expand(check, templates)
    return [check] if whole?(check)

    templates.flat_map { |name| name.include?("%s") ? gems.map { |gem| format(name, gem.short_name) } : [name] }.uniq
  end

  # Gemfile.lock's lines, each under the gem it locks or under the part of
  # the file it is in, so that two versions of the file compare gem by gem.
  class Lockfile
    # Where Bundler writes the lock, relative to the repository.
    PATH = "Gemfile.lock"

    # The sections whose entries lock gems, one indented line a gem, with
    # that gem's dependencies indented below it.
    SPECS = { "GEM" => "    ", "PATH" => "    ", "CHECKSUMS" => "  " }.freeze

    # [text] The file's text.
    def initialize(text)
      @entries = Hash.new { |hash, key| hash[key] = [] }
      section = nil
      name = nil
      text.each_line(chomp: true) do |line|
        section, name = [line, nil] unless line.start_with?(" ") || line.empty?
        name = entry(section, line, name)
        @entries[[section, name]] << line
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
    # dependency, or +nil+ for a line that locks no gem.
    private def entry(section, line, name)
      indent = SPECS[section&.split&.first]
      return nil unless indent
      return name if name && line.start_with?("#{indent}  ")

      line[/\A#{indent}(\S+) \(/, 1]
    end
  end
end
