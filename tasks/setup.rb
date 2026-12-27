# frozen_string_literal: true

require "fileutils"
require "open3"
require "shellwords"
require "timeout"
require "yaml"
require_relative "../vendor/patched_crates"

# Ferro's development tools, from the pins in mise.toml, and its git hooks
# (docs/contributors/design/setup.md). It is what bin/setup and bin/setup.cmd run, as
#
#   mise trust -q mise.toml
#   mise x -- ruby tasks/setup.rb [--gate]
#
# on every system, so Ruby, Rust, and Python are installed, from nothing,
# before it starts. It runs before the bundle exists, so it needs what
# Ruby ships and no gem. It asks nothing and never runs sudo. On Linux,
# the packages CI installs (.github/workflows/ci.yml, "Install display
# servers") come from bin/linux-env where Debian or Ubuntu lacks them; on
# another system, install them first.
#
# Every step does nothing when it is already satisfied, so it is quick and
# safe to run again, and it prints a command only when the command does
# something, showing what it printed only if it changed something or
# failed. A command that fails ends it there, with that command's
# status, after the command and what it printed.
#
# With --gate it installs only what the gate needs, and leaves the git
# hooks alone. .githooks/pre-push runs it so before every
# push, so a fresh checkout needs nothing run first. Without --gate it
# also writes the crates that the gems' Cargo.toml files take and git does
# not hold, for cargo run by hand.
#
# A CI runner (CI=true) installs the bundle as ci.yml does, and runs
# nothing for a person's commits.
#
# It checks out the submodules of the crates Ferro patches, which the
# gems compile (docs/contributors/design/repository.md, "A crate patched
# in vendor/"), where a clone made without --recurse-submodules lacks
# them.
#
# It fetches the repository's release tags, which the tooling's
# tests read (test/tasks/test_changelog_links.rb) and a checkout on a
# build machine lacks. The test fails rather than skips without them under
# the hook or CI, so a dead link cannot reach trunk unseen.
#
# Adapted from Tokra's tasks/setup.rb (setdef/Tokra, plans 073 and 074).
#
# === Example
#
#   Setup.new(root: Dir.pwd, env: ENV.to_h).call("--gate") # => 0
class Setup
  # What a command printed, stdout and stderr together, and its exit status.
  class Result < Data.define(:output, :status)
    def success?
      status.zero?
    end
  end

  # What a command printed on stdout and on stderr, apart, and its exit
  # status.
  Answer = Data.define(:output, :error, :status)

  # Runs commands for real, from an argument list, never a shell string. A
  # command that cannot start has the status 127, as a shell gives it.
  class Shell
    def initialize(env:)
      @env = env
    end

    # Runs +argv+ in +chdir+, with +env+ added to the environment, and
    # returns its Result.
    def capture(*argv, chdir:, env: {})
      output, status = Open3.capture2e(@env.merge(env), [argv.first, argv.first], *argv.drop(1), chdir:)
      Result.new(output:, status: status.exitstatus || 1)
    rescue SystemCallError => e
      Result.new(output: "#{argv.first}: #{e.message}\n", status: 127)
    end

    # Runs +argv+ like #capture, but returns what it printed on stdout and
    # on stderr apart, as an Answer, for a command whose stdout is a value.
    def capture_separately(*argv, chdir:, env: {})
      output, error, status = Open3.capture3(@env.merge(env), [argv.first, argv.first], *argv.drop(1), chdir:)
      Answer.new(output:, error:, status: status.exitstatus || 1)
    rescue SystemCallError => e
      Answer.new(output: "", error: "#{argv.first}: #{e.message}\n", status: 127)
    end

    # The status of a command that +timeout+ ended, as timeout(1) gives it.
    TIMED_OUT = 124

    # Runs +argv+ in +chdir+, with +env+ added to the environment and its
    # output going where ours goes, and returns its exit status. A command
    # still running after +timeout+ seconds is ended, and the status is
    # TIMED_OUT.
    def stream(*argv, chdir:, env: {}, timeout: nil)
      pid = Process.spawn(@env.merge(env), [argv.first, argv.first], *argv.drop(1), chdir:)
      _, status = Timeout.timeout(timeout) { Process.wait2(pid) }
      status.exitstatus || 1
    rescue Timeout::Error
      Process.kill("KILL", pid)
      Process.wait(pid)
      TIMED_OUT
    rescue SystemCallError
      127
    end
  end

  # A step that failed, with the status the process ends with.
  class Failure < StandardError
    attr_reader :status

    def initialize(message, status)
      super(message)
      @status = status
    end
  end

  # The REUSE tool, at CI's version (ci.yml, "Install the REUSE tool").
  REUSE = "reuse[charset-normalizer]==6.2.0"

  # The libclang wheel's version, which bin/clang-headers (ClangHeaders)
  # unpacks the headers of.
  LIBCLANG_VERSION = "18.1.1"

  # ci.yml's Rust components, which the Windows GNU toolchain gets too.
  COMPONENTS = %w[clippy rustfmt].freeze

  # The target of the Rust toolchain the gems build with on Windows, where
  # Ruby is a MinGW build.
  GNU_TARGET = "x86_64-pc-windows-gnu"

  # The target ferro-std builds for on Windows x64, whose shared library of
  # std needs no DLL of GCC's runtime (gems/std/docs/contributors/design.md),
  # which the GNU toolchain gets too.
  GNULLVM_TARGET = "x86_64-pc-windows-gnullvm"

  # What the stub in a clone's hooks folder says about itself. A hook of
  # anyone else's has no such line.
  MARKER = "# ferro pre-push stub, written by bin/setup"

  # The hook the stub hands off to, so every worktree has it.
  STUB = <<~STUB
    #!/bin/sh
    #{MARKER}
    hook="$(git rev-parse --show-toplevel)/.githooks/pre-push"
    [ -x "$hook" ] || exit 0
    exec "$hook" "$@"
  STUB

  # The repository, which the tags come from where the checkout has no
  # remote of its own, as a build machine's may not.
  URL = "https://github.com/setdef/Ferro.git"

  # How long, in seconds, the fetch of the tags may take.
  FETCH_TIMEOUT = 120

  USAGE = "usage: bin/setup [--gate]"

  # +root+ is the checkout, +env+ the environment to read (OS, CI, HOME,
  # XDG_CACHE_HOME, and the rest), +runner+ what runs a command (a
  # Shell, or whatever answers #capture and #stream), +out+ and +err+
  # where it says what it does and what is wrong, and +host_os+ Ruby's
  # name for the system.
  def initialize(root:, env:, runner: Shell.new(env: {}), out: $stdout, err: $stderr, host_os: RbConfig::CONFIG.fetch("host_os"))
    @root = root
    @env = env
    @runner = runner
    @out = out
    @err = err
    @host_os = host_os
  end

  # Sets up and returns the exit status: 0, 2 for a usage error, or the
  # status of the command that failed.
  def call(*args)
    gate = args == ["--gate"]
    unless gate || args.empty?
      @err.puts USAGE
      return 2
    end

    locked { install_tools }
    fetch_tags
    check_out_submodules
    install_bundle
    set_up_a_clone unless gate
    0
  rescue Failure => e
    @err.puts "setup: #{e.message}"
    e.status
  end

  # Writes the pre-push stub into the clone's shared hooks folder, which
  # git reads from every worktree, unless a hook that is not Ferro's is
  # there. The hook it hands off to, .githooks/pre-push, runs the gate on
  # the commit you push. Writing the stub again changes nothing. A
  # clone's pre-commit, which refuses to install under core.hooksPath,
  # and a global hook that dispatches to .git/hooks keep working.
  def install_pre_push_stub
    hooks = File.join(probe("git", "rev-parse", "--path-format=absolute", "--git-common-dir").strip, "hooks")
    stub = File.join(hooks, "pre-push")
    if File.exist?(stub) && File.readlines(stub, chomp: true).none?(MARKER)
      @err.puts "#{stub} exists and is not Ferro's; leaving it, so git push will not run .githooks/pre-push."
    else
      FileUtils.mkdir_p(hooks)
      File.binwrite(stub, STUB)
      File.chmod(0o755, stub)
    end
    stub
  end

  private def windows?
    @env["OS"] == "Windows_NT"
  end

  private def ci?
    @env["CI"] == "true"
  end

  private def home
    @env["HOME"] || @env["USERPROFILE"]
  end

  # The cache folder the tools use: XDG_CACHE_HOME when set, else the
  # platform's own.
  private def cache_home
    xdg = @env["XDG_CACHE_HOME"].to_s
    return xdg unless xdg.empty?

    if windows?
      @env["LOCALAPPDATA"] || File.join(home, "AppData", "Local")
    elsif @host_os.include?("darwin")
      File.join(home, "Library", "Caches")
    else
      File.join(home, ".cache")
    end
  end

  # Where bin/clang-headers unpacks clang's headers, and bin/windows-env
  # reads them.
  private def clang_headers_dir
    cache = @env["XDG_CACHE_HOME"].to_s
    cache = File.join(home, ".cache") if cache.empty?
    File.join(cache, "ferro", "clang-#{LIBCLANG_VERSION}")
  end

  # Runs +argv+ and returns what it printed, for a question to ask of the
  # system; nothing is printed of it.
  private def probe(*argv, env: {})
    @runner.capture(*argv, chdir: @root, env:).output
  end

  private def probe_status(*argv, env: {})
    @runner.capture(*argv, chdir: @root, env:).status
  end

  # Prints +argv+ and runs it, or fails with its status.
  private def run(*argv, env: {})
    @out.puts "+ #{display(argv)}"
    @out.flush
    status = @runner.stream(*argv, chdir: @root, env:)
    raise Failure.new("#{display(argv)} failed with status #{status}", status) unless status.zero?
  end

  # +argv+ as one line, quoting only the words a person could not read
  # back as one.
  private def display(argv)
    argv.map { |word| word.match?(/[\s"'$\\]/) ? word.shellescape : word }.join(" ")
  end

  private def mise(*argv, env: {})
    run("mise", "x", "--", *argv, env:)
  end

  # Two setups at once in one cache break mise's download store, so what
  # this file installs itself goes one setup at a time, under a lock on a
  # file in the cache folder. mise x installed the missing tools before
  # this file started, so no lock of this file's covers that first step.
  private def locked(&)
    lock = File.join(cache_home, "ferro", "setup.lock")
    FileUtils.mkdir_p(File.dirname(lock))
    File.open(lock, File::RDWR | File::CREAT, 0o644) do |file|
      file.flock(File::LOCK_EX)
      yield
    end
  end

  private def install_tools
    # Ruby, Rust, and Python, pinned in mise.toml. mise x installed what
    # was missing before this ran, so this matters for a run that is not
    # under mise x. Naming no tool installs each pin, whatever its os says.
    run("mise", "install") unless probe("mise", "ls", "--missing").strip.empty?
    install_gnu_toolchain if windows?
    install_python_package("reuse", REUSE, REUSE[/==(.*)/, 1])
    return unless windows?

    # libclang for bindgen, which reads Ruby's headers: LLVM's own build,
    # from PyPI's libclang wheel, where CI takes the runner's LLVM. The
    # wheel holds libclang alone, so clang's own headers come from LLVM's
    # clang source release of the same version (bin/clang-headers).
    install_python_package("libclang", "libclang==#{LIBCLANG_VERSION}", LIBCLANG_VERSION)
    mise("ruby", "bin/clang-headers") unless File.exist?(File.join(clang_headers_dir, "include", "stddef.h"))
  end

  # On Windows, both Rubies are MinGW builds, which rb-sys builds only with
  # Rust's GNU target, so Cargo runs the GNU host toolchain of mise.toml's
  # Rust, with CI's components (ci.yml, "Read the toolchain pins"), and the
  # standard library of the gnullvm target, which ferro-std builds for.
  # bin/windows-env selects it.
  private def install_gnu_toolchain
    rust = File.read(File.join(@root, "mise.toml"))[/^rust = "([^"]*)"/, 1]
    toolchain = "#{rust}-#{GNU_TARGET}"
    listed = probe("mise", "x", "--", "rustup", "toolchain", "list").lines.map { |line| line.split.first }
    return if listed.include?(toolchain) && components_installed?(toolchain)

    args = COMPONENTS.flat_map { |name| ["--component", name] }
    mise("rustup", "toolchain", "install", toolchain, "--profile", "minimal", *args, "--target", GNULLVM_TARGET)
  end

  # rustup names an installed component by its target, with no version:
  # clippy-x86_64-pc-windows-gnu for the toolchain
  # 1.99.1-x86_64-pc-windows-gnu.
  private def components_installed?(toolchain)
    installed = probe("mise", "x", "--", "rustup", "component", "list", "--installed", "--toolchain", toolchain).lines.map(&:strip)
    COMPONENTS.all? { |name| installed.include?("#{name}-#{GNU_TARGET}") } &&
      installed.include?("rust-std-#{GNULLVM_TARGET}")
  end

  private def install_python_package(name, requirement, version)
    shown = probe("mise", "x", "--", "python", "-m", "pip", "show", name)
    return if shown[/^Version: (\S+)/, 1] == version

    mise("python", "-m", "pip", "install", "--quiet", requirement)
  end

  # The remote the push goes to, which the hook names in FERRO_PUSH_REMOTE,
  # if the checkout has it; else origin; else the repository's URL. A
  # name the checkout does not have is never fetched from, since it may be
  # a URL that holds a credential, which would then be printed.
  private def tags_source
    remotes = probe("git", "remote").split
    pushed = @env["FERRO_PUSH_REMOTE"].to_s
    return pushed if remotes.include?(pushed)

    remotes.include?("origin") ? "origin" : URL
  end

  # Fetches every tag, so the test of the CHANGELOGs' links has them. It
  # says what it fetches, never asks for a password, and gives up after
  # FETCH_TIMEOUT. A fetch that fails does not stop setup: a checkout that
  # has the tags already goes on, and one that has none fails the test that
  # needs them, which says so.
  private def fetch_tags
    source = tags_source
    @err.puts "setup: fetching the tags from #{source} (git fetch, at most #{FETCH_TIMEOUT} s), for the tests of the CHANGELOGs' links"
    status = @runner.stream("git", "fetch", "--quiet", "--force", "--no-write-fetch-head", source, "+refs/tags/*:refs/tags/*",
      chdir: @root, env: { "GIT_TERMINAL_PROMPT" => "0" }, timeout: FETCH_TIMEOUT)
    @err.puts "setup: could not fetch the tags from #{source} (status #{status}); the tests of the CHANGELOGs' links skip or fail without them" unless status.zero?
  end

  # Checks out the patched crates' submodules where this checkout cannot
  # write the crates, as in a clone made without --recurse-submodules. It
  # says what it fetches, never asks for a password, and gives up after
  # FETCH_TIMEOUT. A linked worktree takes the crates from the main
  # checkout's copies (PatchedCrates), so it fetches nothing.
  private def check_out_submodules
    return if PatchedCrates.new(root: @root).available?

    @err.puts "setup: checking out the patched crates' submodules (git submodule update --init, at most #{FETCH_TIMEOUT} s)"
    argv = %w[git submodule update --init]
    status = @runner.stream(*argv, chdir: @root, env: { "GIT_TERMINAL_PROMPT" => "0" }, timeout: FETCH_TIMEOUT)
    raise Failure.new("#{display(argv)} failed with status #{status}; the gems compile the crates it checks out", status) unless status.zero?
  end

  # A CI runner installs the bundle as ci.yml does: frozen to Gemfile.lock,
  # in vendor/bundle, which a runner that keeps its checkout or caches that
  # folder has from its last run. The bundle compiles Rust gems, which on
  # Linux link the Linux packages and on Windows build with what
  # bin/windows-env sets.
  private def install_bundle
    configure_ci_bundle if ci?
    return if probe_status("mise", "x", "--", *through, "bundle", "check").zero?

    mise(*through, "bundle", "install")
  end

  # What runs a command with the system's build tools: the variables a
  # Windows build needs, or the packages Linux lacks.
  private def through
    windows? ? ["ruby", "bin/windows-env"] : ["bin/linux-env"]
  end

  private def configure_ci_bundle
    # A bundle left half written, a gem's specification without its files,
    # stops Bundler from starting at all once the Bundler the lockfile
    # names is among them: RubyGems finds the specification and cannot load
    # the gem. Nothing repairs that in place, so the folder goes, and the
    # install makes it again.
    bundle = File.join(@root, "vendor", "bundle")
    if !probe_status("mise", "x", "--", "bundle", "--version").zero? && File.exist?(bundle)
      @out.puts "+ rm -rf vendor/bundle"
      FileUtils.rm_rf(bundle)
    end
    configured = bundle_settings
    mise("bundle", "config", "set", "--local", "path", "vendor/bundle") unless configured["BUNDLE_PATH"].to_s == "vendor/bundle"
    mise("bundle", "config", "set", "--local", "frozen", "true") unless configured["BUNDLE_FROZEN"].to_s == "true"
  end

  # What .bundle/config holds, read as Bundler does, as YAML: Bundler 4.1
  # writes a value without quotes where earlier ones quoted it, and the file
  # may be absent or not a mapping.
  private def bundle_settings
    settings = YAML.safe_load_file(File.join(@root, ".bundle", "config"))
    settings.is_a?(Hash) ? settings : {}
  rescue SystemCallError, Psych::SyntaxError
    {}
  end

  # The rest is for a clone a person works in, not for the gate.
  private def set_up_a_clone
    write_crates
    install_hooks
  end

  # The crates a gem's Cargo.toml takes that git does not hold, so that
  # cargo run by hand in a gem's folder finds them. The gate's tasks write
  # those they need themselves. rake says each folder it writes, and nothing
  # when they are all up to date.
  private def write_crates
    argv = ["mise", "x", "--", *through, "bundle", "exec", "rake", "crates"]
    result = @runner.capture(*argv, chdir: @root)
    return if result.success? && result.output.empty?

    @out.puts "+ #{display(argv)}"
    @out.puts result.output
    raise Failure.new("#{display(argv)} failed with status #{result.status}", result.status) unless result.success?
  end

  private def install_hooks
    install_pre_push_stub
    # Where core.hooksPath is set, git runs the hooks in that folder and
    # never this clone's, so the stub runs only if the pre-push hook there
    # hands off to it, and pre-commit refuses to install its own. A CI
    # runner commits nothing. mise.toml leaves
    # pre-commit off Windows, where mise installs it only through pipx.
    hooks_path = probe("git", "config", "--get", "core.hooksPath").strip
    if !hooks_path.empty?
      stub = File.join(probe("git", "rev-parse", "--path-format=absolute", "--git-common-dir").strip, "hooks", "pre-push")
      @err.puts "core.hooksPath is set, so git runs the hooks in #{hooks_path}, not this clone's:"
      @err.puts "git push runs .githooks/pre-push only if the pre-push hook there runs #{stub},"
      @err.puts "and pre-commit's hook is not installed."
    elsif !ci? && !windows?
      mise("pre-commit", "install")
    end
  end
end

if $PROGRAM_NAME == __FILE__
  $stdout.sync = true
  root = File.expand_path("..", __dir__)
  exit Setup.new(root:, env: ENV.to_h, runner: Setup::Shell.new(env: {})).call(*ARGV)
end
