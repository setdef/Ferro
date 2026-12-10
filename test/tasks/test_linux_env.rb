# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

require "test_helper"
require "fileutils"
require "stringio"
require "tmpdir"
require_relative "../../tasks/linux_env"

# Tests bin/linux-env (docs/contributors/design/setup.md, "Linux packages
# without root"): when it runs a command unchanged, and how it brings
# ci.yml's packages without root otherwise. Each test runs LinuxEnv in
# folders of its own, with a stand-in for the runner that answers for
# dpkg-query, apt-get, dpkg-deb, bwrap, and id in Ruby, so it runs on
# every system, starts no process, and touches no network.
class TestLinuxEnv < Minitest::Test
  SIMULATION = <<~TEXT
    NOTE: This is only a simulation!
          apt-get needs root privileges for real execution.
    Reading package lists...
    The following NEW packages will be installed:
      libfoo-dev libfoo1
    Inst libfoo1 (1.2-3 Ubuntu:24.04/noble [amd64])
    Inst libbar2 [2.0-1] (2.0-2 Ubuntu:24.04/noble-updates, Ubuntu:24.04/noble-security [amd64])
    Inst libfoo-dev (1:1.2-3 Ubuntu:24.04/noble [amd64])
    Conf libfoo1 (1.2-3 Ubuntu:24.04/noble [amd64])
    Conf libfoo-dev (1:1.2-3 Ubuntu:24.04/noble [amd64])
  TEXT

  # Answers for the tools LinuxEnv runs, as a Setup::Shell would run them,
  # and logs each call: its arguments and the environment it was given.
  class Tools
    # Each call, as the arguments and the environment it was given.
    attr_reader :calls

    # Whether dpkg-query finds every package installed.
    attr_writer :installed

    # What apt-get --simulate prints.
    attr_writer :simulation

    # What apt-get download prints when it fails, as a mirror newer than
    # the system's package lists makes it, unless it reads lists of
    # LinuxEnv's own.
    attr_writer :stale

    # The paths each package ships besides usr/share/NAME/NAME, by name.
    attr_reader :files

    def initialize
      @calls = []
      @installed = false
      @simulation = SIMULATION
      @stale = nil
      @files = {}
      @failures = {}
    end

    # Makes +command+, a tool's name or its name and first argument, print
    # +output+ and fail.
    def fail_with(command, output)
      @failures[command] = output
    end

    def capture(*argv, chdir:, env: {})
      @calls << [argv, env]
      failure = @failures[argv.first] || @failures[argv.first(2).join(" ")]
      return Setup::Result.new(output: failure, status: 100) if failure

      case argv
      in ["apt-get", "--simulate", *] then Setup::Result.new(output: @simulation, status: 0)
      in ["apt-get", "download", *specs] then download(specs, chdir)
      in ["dpkg-deb", "-x", deb, root] then unpack(deb, root)
      else Setup::Result.new(output: "", status: 0)
      end
    end

    def capture_separately(*argv, chdir:, env: {})
      @calls << [argv, env]
      failure = @failures[argv.first]
      return Setup::Answer.new(output: "", error: failure, status: 1) if failure

      case argv
      in ["dpkg-query", "-W", "-f", _, *packages]
        Setup::Answer.new(output: packages.map { @installed ? "ii \n" : "un \n" }.join, error: "", status: 0)
      in ["id", "-un"] then Setup::Answer.new(output: "builder\n", error: "", status: 0)
      end
    end

    # Writes a file named as apt names it for each name=version in +specs+,
    # which hold the name, into +dir+.
    private def download(arguments, dir)
      specs = []
      options = []
      rest = arguments.dup
      while (argument = rest.shift)
        if argument == "-o"
          options << rest.shift
        else
          specs << argument
        end
      end
      if @stale && options.none? { |option| option.start_with?("Dir::State::Lists=") }
        return Setup::Result.new(output: @stale, status: 100)
      end

      specs.each do |spec|
        name, version = spec.split("=", 2)
        File.write(File.join(dir, "#{name}_#{version.sub(':', '%3a')}_amd64.deb"), name)
      end
      Setup::Result.new(output: "", status: 0)
    end

    # Unpacks +deb+ into +root+ as usr/share/NAME/NAME, and the paths
    # #files gives for it.
    private def unpack(deb, root)
      name = File.read(deb)
      [File.join("usr/share", name, name), *@files.fetch(name, [])].each do |path|
        FileUtils.mkdir_p(File.dirname(File.join(root, path)))
        File.write(File.join(root, path), name)
      end
      Setup::Result.new(output: "", status: 0)
    end
  end

  def setup
    @dir = File.realpath(Dir.mktmpdir("linux_env"))
    @tools = Tools.new
    @checkout = File.join(@dir, "checkout")
    Dir.mkdir(@checkout)
    @status = File.join(@dir, "status")
    File.write(@status, "Package: one\n")
    @host = File.join(@dir, "host")
    FileUtils.mkdir_p(File.join(@host, "usr/share/host"))
    File.write(File.join(@host, "usr/share/host/file"), "host")
  end

  def teardown
    FileUtils.rm_rf(@dir) if @dir
  end

  private def linux_env(linux: true, env: {}, runner: @tools)
    LinuxEnv.new(checkout: @checkout, packages: %w[libfoo-dev xdotool], linux:, status: @status, host: @host, env:,
      runner:, err: StringIO.new)
  end

  # Each call of the tool +name+, as its arguments.
  private def calls(name)
    @tools.calls.map(&:first).select { |argv| argv.first == name }.map { |argv| argv.drop(1) }
  end

  private def home = File.join(@checkout, "tmp/linux-env")

  # The one build there is, by its folder.
  private def build
    builds = Dir.children(home) - %w[apt debs lock]

    assert_equal 1, builds.size, builds.inspect
    File.join(home, builds.first)
  end

  private def wrapped(build, *command)
    [
      "bwrap",
      "--dev-bind",
      "/",
      "/",
      "--ro-bind",
      "/usr",
      "#{build}/host/usr",
      "--ro-bind",
      "#{build}/farm/usr",
      "/usr",
      "--setenv",
      "FERRO_LINUX_ENV",
      build,
      *command,
]
  end

  def test_the_packages_are_those_ci_installs
    root = File.expand_path("../..", __dir__)
    packages = LinuxEnv.new(checkout: root).packages

    assert_includes packages, "libclang-dev"
    assert_includes packages, "xdotool"
    refute_includes packages, "--no-install-recommends"
  end

  def test_off_linux_it_runs_the_command_unchanged_and_asks_nothing
    assert_equal %w[echo hi], linux_env(linux: false).command(%w[echo hi])
    assert_empty calls("dpkg-query")
  end

  # Off Debian's family there is no dpkg-query to start, which a real
  # Setup::Shell answers with the status 127. Its PATH holds nothing, since
  # a Debian system has the real dpkg-query.
  def test_without_dpkg_query_it_runs_the_command_unchanged
    nothing = File.join(@dir, "nothing")
    Dir.mkdir(nothing)

    assert_equal %w[echo hi], linux_env(runner: Setup::Shell.new(env: { "PATH" => nothing })).command(%w[echo hi])
    refute_path_exists home
  end

  # As on CI, and wherever ci.yml's apt-get install has run.
  def test_with_every_package_installed_it_runs_the_command_unchanged
    @tools.installed = true

    assert_equal %w[echo hi], linux_env.command(%w[echo hi])
    assert_equal [["-W", "-f", "${db:Status-Abbrev}\\n", "libfoo-dev", "xdotool"]], calls("dpkg-query")
    assert_empty calls("apt-get")
    refute_path_exists home
  end

  def test_under_itself_it_runs_the_command_unchanged
    assert_equal %w[echo hi], linux_env(env: { "FERRO_LINUX_ENV" => "/somewhere" }).command(%w[echo hi])
    assert_empty calls("dpkg-query")
  end

  def test_with_packages_missing_it_fetches_and_unpacks_what_apt_would_install_and_wraps_the_command
    command = linux_env.command(%w[echo hi])

    assert_equal [
      %w[--simulate --no-install-recommends install libfoo-dev xdotool],
      %w[download libfoo1=1.2-3 libbar2=2.0-2 libfoo-dev=1:1.2-3],
], calls("apt-get")
    debs = File.join(home, "debs")

    assert_equal %w[libbar2_2.0-2_amd64.deb libfoo-dev_1%3a1.2-3_amd64.deb libfoo1_1.2-3_amd64.deb],
      Dir.children(debs).sort
    assert_equal %w[libfoo1_1.2-3_amd64.deb libbar2_2.0-2_amd64.deb libfoo-dev_1%3a1.2-3_amd64.deb],
      calls("dpkg-deb").map { |call| File.basename(call[1]) }
    assert_equal wrapped(build, "echo", "hi"), command
    assert_equal "libfoo1", File.read(File.join(build, "farm/usr/share/libfoo1/libfoo1"))
    assert_equal File.join(build, "host/usr/share/host"), File.readlink(File.join(build, "farm/usr/share/host"))
  end

  # apt prints its simulation in the language of the environment, and
  # LinuxEnv reads it in English.
  def test_every_tool_runs_in_the_c_locale
    linux_env.command(%w[true])

    assert_equal [{ "LC_ALL" => "C" }], @tools.calls.map(&:last).uniq
  end

  def test_packages_that_ship_etc_get_etc_bound_too
    @tools.files["libfoo1"] = %w[etc/xdg/foo/foorc]
    FileUtils.mkdir_p(File.join(@host, "etc"))
    command = linux_env.command(%w[true])

    assert_equal [
      "bwrap",
      "--dev-bind",
      "/",
      "/",
      "--ro-bind",
      "/usr",
      "#{build}/host/usr",
      "--ro-bind",
      "/etc",
      "#{build}/host/etc",
      "--ro-bind",
      "#{build}/farm/usr",
      "/usr",
      "--ro-bind",
      "#{build}/farm/etc",
      "/etc",
      "--setenv",
      "FERRO_LINUX_ENV",
      build,
      "true",
], command
  end

  def test_a_second_run_reuses_the_build_and_fetches_and_unpacks_nothing
    first = linux_env.command(%w[true])
    @tools.calls.clear
    second = linux_env.command(%w[true])

    assert_equal first, second
    assert_empty calls("apt-get")
    assert_empty calls("dpkg-deb")
  end

  # Installing or upgrading a system package changes what is missing.
  def test_a_changed_status_builds_again_downloads_only_what_is_new_and_removes_the_old
    linux_env.command(%w[true])
    old = build
    File.write(@status, "Package: two\n")
    @tools.simulation = "Inst libfoo1 (1.2-3 Ubuntu:24.04/noble [amd64])\n" \
      "Inst libnew1 (5 Ubuntu:24.04/noble [amd64])\n"
    @tools.calls.clear
    command = linux_env.command(%w[true])

    assert_equal [%w[download libnew1=5]], calls("apt-get").drop(1)
    refute_equal old, build
    refute_path_exists old
    assert_equal %w[libfoo1_1.2-3_amd64.deb libnew1_5_amd64.deb], Dir.children(File.join(home, "debs")).sort
    assert_equal wrapped(build, "true"), command
  end

  def test_a_failed_download_keeps_no_file_and_says_what_apt_said
    @tools.fail_with("apt-get download", "E: Failed to fetch libfoo1 404 Not Found")
    error = assert_raises(LinuxEnv::Failure) { linux_env.command(%w[true]) }

    assert_includes error.message, "404 Not Found"
    assert_empty Dir.children(File.join(home, "debs"))
  end

  # A mirror keeps only each package's newest version, so system lists
  # older than it name files it no longer has. apt-get update then fills
  # lists of LinuxEnv's own, which needs no root, and apt resolves and
  # downloads again against those, as the user id names, since apt cannot
  # change user without root.
  def test_lists_older_than_the_mirror_are_fetched_afresh_into_a_folder_of_its_own
    @tools.stale = "E: Failed to fetch libfoo1 404 Not Found"
    command = linux_env.command(%w[true])
    own = %W[
      -o
      Dir::State::Lists=#{home}/apt/lists
      -o
      Dir::Cache=#{home}/apt/cache
      -o
      Debug::NoLocking=true
      -o
      APT::Sandbox::User=builder
]

    assert_equal [
      %w[--simulate --no-install-recommends install libfoo-dev xdotool],
      %w[download libfoo1=1.2-3 libbar2=2.0-2 libfoo-dev=1:1.2-3],
      ["update", *own],
      ["--simulate", "--no-install-recommends", "install", "libfoo-dev", "xdotool", *own],
      ["download", "libfoo1=1.2-3", "libbar2=2.0-2", "libfoo-dev=1:1.2-3", *own],
    ], calls("apt-get")
    assert_equal [["-un"]], calls("id")
    assert_equal wrapped(build, "true"), command
    assert_equal %w[libbar2_2.0-2_amd64.deb libfoo-dev_1%3a1.2-3_amd64.deb libfoo1_1.2-3_amd64.deb],
      Dir.children(File.join(home, "debs")).sort
    assert_path_exists File.join(home, "apt/lists/partial")
  end

  def test_a_failed_simulation_says_what_apt_said
    @tools.fail_with("apt-get --simulate", "E: Package xdotool has no installation candidate")
    error = assert_raises(LinuxEnv::Failure) { linux_env.command(%w[true]) }

    assert_includes error.message, "has no installation candidate"
  end

  def test_lists_that_cannot_be_fetched_say_what_apt_said
    @tools.stale = "E: Failed to fetch libfoo1 404 Not Found"
    @tools.fail_with("apt-get update", "E: The repository is not signed")
    error = assert_raises(LinuxEnv::Failure) { linux_env.command(%w[true]) }

    assert_includes error.message, "could not fetch the package lists"
    assert_includes error.message, "is not signed"
  end

  def test_an_id_that_cannot_name_the_user_says_what_it_said
    @tools.stale = "E: Failed to fetch libfoo1 404 Not Found"
    @tools.fail_with("id", "id: cannot find name for user ID 1234")
    error = assert_raises(LinuxEnv::Failure) { linux_env.command(%w[true]) }

    assert_includes error.message, "cannot find name for user ID 1234"
    assert_empty calls("apt-get").select { |call| call.first == "update" }
  end

  def test_a_build_cut_short_is_built_again
    linux_env.command(%w[true])
    File.delete(File.join(build, "ready"))
    @tools.calls.clear
    command = linux_env.command(%w[true])

    assert_equal 3, calls("dpkg-deb").size
    assert_path_exists File.join(build, "ready")
    assert_equal wrapped(build, "true"), command
  end

  def test_settings_schemas_and_pixbuf_loaders_are_compiled_in_the_writable_tree
    @tools.files["libfoo1"] = %w[
      usr/share/glib-2.0/schemas/org.foo.gschema.xml
      usr/lib/x86_64-linux-gnu/gdk-pixbuf-2.0/2.10.0/loaders/libpng.so
      usr/lib/x86_64-linux-gnu/gdk-pixbuf-2.0/gdk-pixbuf-query-loaders
    ]
    linux_env.command(%w[true])
    writable = [
      "--dev-bind",
      "/",
      "/",
      "--ro-bind",
      "/usr",
      "#{build}/host/usr",
      "--bind",
      "#{build}/farm/usr",
      "/usr",
      "--setenv",
      "FERRO_LINUX_ENV",
      build,
]

    assert_equal [
      [*writable, "glib-compile-schemas", "/usr/share/glib-2.0/schemas"],
      [*writable, "/usr/lib/x86_64-linux-gnu/gdk-pixbuf-2.0/gdk-pixbuf-query-loaders", "--update-cache"],
],
      calls("bwrap")
  end

  def test_a_cache_that_fails_to_build_says_what_its_tool_said
    @tools.files["libfoo1"] = %w[usr/share/glib-2.0/schemas/org.foo.gschema.xml]
    @tools.fail_with("bwrap", "bad schema")
    error = assert_raises(LinuxEnv::Failure) { linux_env.command(%w[true]) }

    assert_includes error.message, "bad schema"
    refute_path_exists File.join(build, "ready")
  end

  def test_no_cache_is_made_where_no_package_has_its_files
    linux_env.command(%w[true])

    assert_empty calls("bwrap")
  end

  def test_the_simulations_inst_lines_upgrades_among_them_are_the_packages
    assert_equal [
      LinuxEnv::Package.new(name: "libfoo1", version: "1.2-3", arch: "amd64"),
      LinuxEnv::Package.new(name: "libbar2", version: "2.0-2", arch: "amd64"),
      LinuxEnv::Package.new(name: "libfoo-dev", version: "1:1.2-3", arch: "amd64"),
],
      LinuxEnv.simulated(SIMULATION)
  end

  def test_a_package_names_the_file_apt_writes_for_it
    assert_equal "libfoo-dev_1%3a1.2-3_amd64.deb", LinuxEnv::Package.new(name: "libfoo-dev", version: "1:1.2-3", arch: "amd64").deb
    assert_equal "fonts-x_2_all.deb", LinuxEnv::Package.new(name: "fonts-x:all", version: "2", arch: "all").deb
    assert_equal "libfoo-dev=1:1.2-3", LinuxEnv::Package.new(name: "libfoo-dev", version: "1:1.2-3", arch: "amd64").spec
  end

  # A merged /usr system's dpkg puts what a package ships in /lib into
  # /usr/lib, through the link.
  def test_what_a_package_ships_in_lib_moves_into_usr
    root = File.join(@dir, "root")
    FileUtils.mkdir_p(File.join(root, "lib/x86_64-linux-gnu"))
    FileUtils.mkdir_p(File.join(root, "usr/lib/x86_64-linux-gnu"))
    File.write(File.join(root, "lib/x86_64-linux-gnu/liba.so.1"), "a")
    File.write(File.join(root, "usr/lib/x86_64-linux-gnu/libb.so.1"), "b")
    FileUtils.mkdir_p(File.join(root, "sbin"))
    File.write(File.join(root, "sbin/tool"), "t")
    FileUtils.mkdir_p(File.join(@host, "usr/lib"))
    FileUtils.mkdir_p(File.join(@host, "usr/sbin"))
    File.symlink("usr/lib", File.join(@host, "lib"))
    File.symlink("usr/sbin", File.join(@host, "sbin"))
    LinuxEnv.merge_usr(root, host: @host)

    assert_equal %w[usr], Dir.children(root)
    assert_equal %w[liba.so.1 libb.so.1], Dir.children(File.join(root, "usr/lib/x86_64-linux-gnu")).sort
    assert_equal "t", File.read(File.join(root, "usr/sbin/tool"))
  end

  def test_where_the_system_keeps_lib_apart_it_stays_apart
    root = File.join(@dir, "root")
    FileUtils.mkdir_p(File.join(root, "lib"))
    FileUtils.mkdir_p(File.join(@host, "lib"))
    LinuxEnv.merge_usr(root, host: @host)

    assert_equal %w[lib], Dir.children(root)
  end

  def test_the_tree_of_links_joins_folders_lets_the_unpacked_file_win_and_copies_links
    ours = File.join(@dir, "ours")
    host = File.join(@dir, "hostusr")
    FileUtils.mkdir_p(File.join(ours, "lib/gnu/clang"))
    FileUtils.mkdir_p(File.join(host, "lib/gnu"))
    FileUtils.mkdir_p(File.join(host, "local/bin"))
    File.write(File.join(ours, "lib/gnu/clang/stdbool.h"), "ours")
    File.write(File.join(ours, "lib/gnu/libfoo.so.1"), "ours")
    File.symlink("libfoo.so.1", File.join(ours, "lib/gnu/libfoo.so"))
    File.write(File.join(host, "lib/gnu/libfoo.so.1"), "host")
    File.write(File.join(host, "lib/gnu/libc.so.6"), "host")
    File.symlink("../../run/x", File.join(host, "lib/gnu/up"))
    farm = File.join(@dir, "farm")
    LinuxEnv.farm(farm, ours:, host:, link: "/bound/usr")

    assert_equal %w[lib local], Dir.children(farm).sort
    assert_equal "/bound/usr/local", File.readlink(File.join(farm, "local"))
    refute File.symlink?(File.join(farm, "lib/gnu"))
    assert_equal %w[clang libc.so.6 libfoo.so libfoo.so.1 up], Dir.children(File.join(farm, "lib/gnu")).sort
    assert_equal File.join(ours, "lib/gnu/clang"), File.readlink(File.join(farm, "lib/gnu/clang"))
    assert_equal File.join(ours, "lib/gnu/libfoo.so.1"), File.readlink(File.join(farm, "lib/gnu/libfoo.so.1"))
    assert_equal "libfoo.so.1", File.readlink(File.join(farm, "lib/gnu/libfoo.so"))
    assert_equal "/bound/usr/lib/gnu/libc.so.6", File.readlink(File.join(farm, "lib/gnu/libc.so.6"))
    assert_equal "../../run/x", File.readlink(File.join(farm, "lib/gnu/up"))
  end
end
