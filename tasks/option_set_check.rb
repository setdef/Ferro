# frozen_string_literal: true

require "fileutils"
require "open3"
require "rake"
require "tmpdir"
require_relative "beside"
require_relative "impact"

# One option set of one gem, checked beside the pre-push gate
# (docs/contributors/design/gate.md, "Option sets beside the gate"): its
# tests that leave the desktop alone, its signature checks, and, where it
# documents something no default build does, the documentation checks in a
# rake beside the gate's checks, and its desktop tests after the gate's own.
# The pre-push hook checks the sets of the gems a push changes, and CI's
# options job those of its system for the gems it checks, one at a time, each
# in one rake (OptionSetCheck.run_all; "Option sets in CI").
#
# FERRO_OPTIONS chooses a set as the Rakefile loads, and a build with a
# set writes the gem's extension where the default build writes it, into
# the gem's lib, which the gate's tests load, and into the target folder.
# So a set builds in a git worktree at the commit the gate checks, with a
# target folder in it, and takes the repository's bundle. The hook starts
# several sets at once, each in a checkout of its own. CI checks a gem's
# sets in turn, in one checkout, where the gems the gem needs compile once.
class OptionSetCheck
  # The tasks a set's rake runs that leave the desktop alone, by the gem's
  # short name: test:<gem>'s tests that do, and the signature checks.
  CORE = %w[test:core:%s rbs:validate:%s steep:%s rbs:parity:%s].freeze

  # The signature checks of CORE that read only the signature files and
  # the Ruby the build keeps (FerroGem#absent_sigs, FerroGem#absent_code),
  # and not the extension. For a set that keeps the files the default
  # build keeps, they read what the gate's own checks of the gem read, and
  # for one that Linux checks too, what they read there.
  STATIC = %w[rbs:validate:%s steep:%s].freeze

  # test:<gem>'s slow tests, where the gem has them, which the rake of
  # CORE runs after them, and which the pre-push hook leaves to CI
  # (docs/contributors/design/gate.md, "The slow tests").
  SLOW = "test:slow:%s"

  # The rest of test:<gem>, its desktop tests, where the gem has them.
  DESKTOP = "test:desktop:%s"

  # Checks each of +checks+ at +head+, one after another, and raises
  # Beside::Failure, once every one has ended, unless all passed. A set's
  # tests run while nothing else in the process builds or tests, since a
  # test that takes under a second has passed the watchdog's 60 s on a
  # runner with other builds beside it (setdef/Ferro#335). A set that fails
  # does not stop the others, so one run reports every failed set.
  #
  # The sets of a gem share a checkout (+in_turn+). The first starts it from
  # nothing, and once one has passed, the next takes the gems the gem needs
  # as that one compiled them.
  #
  # [checks] OptionSetChecks made with +in_turn+.
  # [head] The commit to check.
  # [out] Where each set's output goes, once its checks have ended.
  def self.run_all(checks, head, out: $stdout)
    started = []
    passed = []
    failures = checks.filter_map do |check|
      check.clear unless started.include?(check.gem)
      started << check.gem
      check.start(head, needs_compiled: passed.include?(check.gem))
      check.finish(out:)
      passed << check.gem
      nil
    rescue Beside::Failure => e
      e.message
    end
    raise Beside::Failure, failures.join("; ") unless failures.empty?
  end

  # The share of +checks+ that the part +part+ names, as INDEX/COUNT with
  # INDEX from 0, takes when COUNT jobs check them between them: every
  # COUNT-th, from the INDEX-th, so that one gem's sets go to every part.
  # Every check when +part+ is empty. Raises ArgumentError for any other
  # text, or for a part that does not exist.
  def self.part(checks, part)
    return checks if part.to_s.empty?

    match = %r{\A(\d+)/(\d+)\z}.match(part)
    raise ArgumentError, "the option sets' part is #{part.inspect}, not INDEX/COUNT" unless match

    index, count = match.captures.map { |number| Integer(number, 10) }
    raise ArgumentError, "part #{index} of #{count} does not exist" unless (0...count).cover?(index)

    checks.select.with_index { |_, place| place % count == index }
  end

  # A commit of what the checkout at +root+ holds: HEAD where nothing has
  # changed since, or else one that no branch has, of HEAD with every change and
  # each new file that git doesn't ignore, made in an index of its own.
  def self.checkout_commit(root: Dir.pwd)
    Dir.mktmpdir("ferro-checkout") do |tmp|
      git = lambda do |*command|
        output, status = Open3.capture2({ "GIT_INDEX_FILE" => File.join(tmp, "index") }, "git", *command, chdir: root)
        status.success? ? output.strip : raise("git #{command.first} failed")
      end
      git.call("read-tree", "HEAD")
      git.call("add", "--all")
      tree = git.call("write-tree")
      next git.call("rev-parse", "HEAD") if tree == git.call("rev-parse", "HEAD^{tree}")

      git.call("commit-tree", tree, "-p", "HEAD", "-m", "The checkout's changes, for its option sets")
    end
  end

  # The FerroGem.
  attr_reader :gem

  # The option set's name.
  attr_reader :set

  # [gem] The FerroGem.
  # [set] The name of one of its option sets.
  # [root] The repository's checkout.
  # [in_turn] Whether the gem's sets are checked one after another, and so
  #   share a checkout.
  def initialize(gem, set, root: Dir.pwd, in_turn: false)
    @gem = gem
    @set = set
    @root = root
    @in_turn = in_turn
  end

  # The set as FERRO_OPTIONS names it: <tt>usage_lib:validation</tt>.
  def label
    "#{gem.short_name}:#{set}"
  end

  # The set's checkout, under the repository's tmp, or the one of all the
  # gem's sets where they are checked in turn.
  def dir
    @in_turn ? File.join(@root, "tmp", "option-sets-in-turn", gem.short_name) : File.join(@root, "tmp", "option-sets", gem.short_name, set)
  end

  # What the set's rakes run with: FERRO_OPTIONS naming the set, the
  # checkout's Gemfile with the repository's bundle, and the checkout's
  # own target folder.
  def env
    target = File.join(dir, "target")
    {
      "FERRO_OPTIONS" => label,
      "BUNDLE_GEMFILE" => File.join(dir, "Gemfile"),
      "RB_SYS_CARGO_TARGET_DIR" => target,
      "CARGO_TARGET_DIR" => target,
      **bundle_env,
    }
  end

  # The tasks the set's rakes run, in order.
  def tasks
    [*core_tasks, *desktop_tasks]
  end

  # Deletes the set's checkout, with everything compiled in it. Cargo gives
  # a gem's shared library one file name whatever its features, and takes the
  # file there for a build it made before, though another set's build has
  # replaced it since. So a checkout that sets share must not build one set
  # twice (docs/contributors/design/gate.md, "Option sets in CI").
  def clear
    FileUtils.rm_rf(dir)
  end

  # Moves the set's checkout to +head+, making it first if it has none,
  # and starts its checks that leave the desktop alone beside this rake, or
  # all of them where the gem's sets are checked in turn, since no other
  # desktop test runs then. With +needs_compiled+, the gems the gem needs are
  # compiled there already.
  def start(head, needs_compiled: false)
    checkout(head)
    assumed = needs_compiled ? assume(gem.with_needed - [gem]) : []
    @beside = Beside.new("options:#{label}", log: File.join(@root, "tmp", "options-#{gem.short_name}-#{set}.log"),
      command: [Gem.ruby, "-S", "rake", *assumed, *(@in_turn ? tasks : core_tasks)], env:, chdir: dir).start
  end

  # Waits for the checks started beside this rake, then runs the set's
  # desktop tests, unless they were among those checks, in this one's stead,
  # after the gate's own, since two runs of desktop tests at once would race
  # for the session. Raises Beside::Failure if either fails.
  def finish(out: $stdout)
    @beside.wait!(out:)
    return if @in_turn || desktop_tasks.empty?

    command = [Gem.ruby, "-S", "rake", *assume(gem.with_needed), *desktop_tasks]
    out.puts "#{label}: #{desktop_tasks.join(' ')}"
    raise Beside::Failure, "#{label}'s desktop tests failed" unless system(env, *command, chdir: dir)
  end

  # Waits for the checks started beside this rake, if they are still
  # running, and raises Beside::Failure if they failed.
  def wait!(out: $stdout)
    @beside&.wait!(out:)
  end

  # The tasks that have a rake take +gems+ as compiled.
  private def assume(gems)
    gems.map { |each| "compile:assume:#{each.short_name}" }
  end

  # CORE, without the checks of STATIC where another run makes them, since
  # Steep takes seconds of every processor to repeat one.
  private def core_tasks
    repeated = default_files? || checked_on_linux?
    [*(repeated ? CORE - STATIC : CORE).map { |name| format(name, gem.short_name) }, *document_tasks, *defined(SLOW)]
  end

  # The documentation checks, for a set that documents something no earlier
  # run of them reads (FerroGem#documenting_sets_on).
  private def document_tasks
    return [] unless gem.documenting_sets_on.include?(set)

    Impact::DOCUMENTS.map { |name| format(name, gem.short_name) }
  end

  # Whether the set's build keeps the signature files and the Ruby that the
  # default build keeps, which the gate's own checks of the gem read.
  private def default_files?
    gem.absent_sigs(env) == gem.absent_sigs({}) && gem.absent_code(env) == gem.absent_code({})
  end

  # Whether this system isn't Linux, and Linux checks the set too, so its
  # checks there read the files STATIC would read here.
  private def checked_on_linux?
    FerroGem.host_platform != "linux" && gem.option_sets_on("linux").include?(set)
  end

  private def desktop_tasks
    defined(DESKTOP)
  end

  # The task +template+ names for the gem, if the gem has it.
  private def defined(template)
    name = format(template, gem.short_name)
    Rake::Task.task_defined?(name) ? [name] : []
  end

  # The repository's bundle, for the checkout's Gemfile: Bundler reads a
  # relative path from its settings against the Gemfile's folder, so the
  # path goes absolute.
  private def bundle_env
    return {} unless defined?(Bundler)

    path = Bundler.settings[:path]
    {
      "BUNDLE_PATH" => (File.expand_path(path, Bundler.root) if path),
      "BUNDLE_FROZEN" => ("true" if Bundler.frozen_bundle?),
    }.compact
  end

  # The checkout of +head+: the one there, moved, or, when it is missing or
  # broken, a new git worktree.
  private def checkout(head)
    return if File.exist?(File.join(dir, ".git")) && git("-C", dir, "checkout", "-q", "--force", "--detach", head)

    FileUtils.rm_rf(dir)
    git("worktree", "prune")
    FileUtils.mkdir_p(File.dirname(dir))
    raise Beside::Failure, "#{label}: git worktree add #{dir} failed" unless git("worktree", "add", "-q", "--detach", dir, head)
  end

  private def git(*)
    output, status = Open3.capture2e("git", *, chdir: @root)
    $stderr.print output unless status.success?
    status.success?
  end
end
