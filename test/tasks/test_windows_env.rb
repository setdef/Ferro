# frozen_string_literal: true

require "test_helper"
require "tempfile"
require "fileutils"
require "open3"
require "stringio"
require "tmpdir"
require "yaml"
require_relative "../../tasks/windows_env"

# Tests tasks/windows_env.rb (docs/contributors/design/setup.md): the command it
# runs gets what CI's Windows job sets for Rust
# and bindgen (.github/workflows/ci.yml), worked out from the Ruby, the
# Python, and the Rust pin of the checkout. WindowsEnv runs in folders of its own, beside a
# mise.toml of its own, with a runner that answers ruby and python by
# printing where RubyInstaller's MSYS2 and the libclang wheel would be, the
# way Windows spells a path, and records the command, so the tests run on
# every system and start nothing.
class TestWindowsEnv < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)

  # Answers ruby and python as told, and records every command with the
  # environment it was given.
  class Runner
    attr_reader :asked, :streamed
    attr_accessor :status

    def initialize
      @asked = []
      @streamed = []
      @answers = {}
      @status = 0
    end

    # Makes the command that starts with +program+ print +output+, or fail
    # with +error+ and +status+.
    def answer(program, output: "", error: "", status: 0)
      @answers[program] = Setup::Answer.new(output:, error:, status:)
    end

    def capture_separately(*argv, chdir:, env: {})
      @asked << [argv, chdir, env]
      @answers.fetch(argv.first)
    end

    def stream(*argv, chdir:, env: {})
      @streamed << [argv, chdir, env]
      @status
    end
  end

  def setup
    @dir = File.realpath(Dir.mktmpdir("windows_env"))
    @cache = File.join(@dir, "cache")
    @resource = File.join(@cache, "ferro/clang-18.1.1")
    FileUtils.mkdir_p(File.join(@resource, "include"))
    File.write(File.join(@resource, "include/stddef.h"), "")
    File.write(File.join(@dir, "mise.toml"), %([tools]\nruby = "4.0.10"\nrust = "1.2.3"\n))
    @sysroot = File.join(@dir, "msys64/ucrt64")
    FileUtils.mkdir_p(File.join(@sysroot, "include"))
    File.write(File.join(@sysroot, "include/stdio.h"), "")
    @libclang = File.join(@dir, "site-packages/clang/native")
    FileUtils.mkdir_p(@libclang)
    File.write(File.join(@libclang, "libclang.dll"), "")
    @msys = File.join(@dir, "msys64")
    FileUtils.mkdir_p(File.join(@msys, "ucrt64/bin"))
    FileUtils.mkdir_p(File.join(@msys, "usr/bin"))
    File.write(File.join(@msys, "ucrt64/bin/gcc.exe"), "")
    @runner = Runner.new
    @runner.answer("ruby", output: windows(@sysroot))
    @runner.answer("python", output: "#{windows(@libclang)}\r\n")
    @env = { "XDG_CACHE_HOME" => @cache, "PATH" => File.join(@msys, "usr/bin") }
  end

  def teardown
    FileUtils.rm_rf(@dir) if @dir
  end

  # How RubyInstaller and Python print a path on Windows: backslashes.
  private def windows(path) = path.tr("/", "\\")

  private def windows_env
    @err = StringIO.new
    WindowsEnv.new(checkout: @dir, env: @env, runner: @runner, err: @err)
  end

  private def run_env(*argv)
    windows_env.call(argv)
  end

  private def added = @runner.streamed.last[2]

  def test_the_command_runs_with_its_arguments_and_the_rust_pin_on_the_gnu_host
    status = run_env("bundle", "exec", "rake", "two words")

    assert_equal 0, status, @err.string
    assert_equal [["bundle", "exec", "rake", "two words"]], @runner.streamed.map(&:first)
    assert_equal Dir.pwd, @runner.streamed.last[1]
    assert_equal "1.2.3-x86_64-pc-windows-gnu", added["RUSTUP_TOOLCHAIN"]
  end

  # RubyInstaller's bundle, rake, and gem are a Ruby script with a .bat
  # file beside it, and Windows starts a .bat through cmd.exe, which reads
  # | & < > ^ and % in an argument as its own. A Rake filter such as
  # N=/a|b/ then pipes into a program named b. Ruby starts the script
  # itself, with no cmd.exe, as Beside's commands do.
  def test_a_ruby_script_with_a_batch_file_beside_it_starts_through_ruby_not_cmd_exe
    bin = File.join(@dir, "ruby/bin")
    FileUtils.mkdir_p(bin)
    %w[bundle bundle.bat cargo cargo.exe].each { |name| File.write(File.join(bin, name), "") }
    @env["PATH"] = [windows(bin), @env["PATH"]].join(File::PATH_SEPARATOR)

    run_env("bundle", "exec", "rake", "N=/a|b/")
    run_env("cargo", "build")

    assert_equal [%w[ruby -S bundle exec rake N=/a|b/], %w[cargo build]], @runner.streamed.map(&:first)
  end

  # mise.toml names the folder of Ruby 4.1 on Windows in FERRO_WINDOWS_RUBY,
  # which mise installs. The command runs on it, with the
  # MSYS2 the gems compile with on PATH, its compiler's folder and its
  # usr/bin with make, as ci.yml's Windows jobs put them there.
  def test_the_command_runs_on_ruby_4_1_with_the_msys2_s_programs_where_mise_toml_names_its_folder
    ruby = installed_ruby
    status = run_env("bundle", "install")

    assert_equal 0, status, @err.string
    entries = added["PATH"].split(File::PATH_SEPARATOR)

    assert_equal [File.join(ruby, "bin"), File.join(@sysroot, "bin"), File.join(@msys, "usr/bin"), File.join(@msys, "usr/bin")], entries
  end

  # rb-sys's build script runs again when RUBY changes, and not when PATH
  # does, so a target folder that compiled against another Ruby would keep
  # that Ruby's bindings. The folder's name changes with every Ruby 4.1, so
  # RUBY does too.
  def test_ruby_names_ruby_4_1_s_executable_for_rb_sys
    ruby = installed_ruby
    run_env("recorder")

    assert_equal File.join(ruby, "bin", "ruby.exe"), added["RUBY"]

    @env["FERRO_WINDOWS_RUBY"] = ""
    run_env("recorder")

    refute added.key?("RUBY")
  end

  # Ruby 4.0, which runs windows-env, finds the MSYS2, so it is asked before
  # Ruby 4.1 is first on PATH.
  def test_the_msys2_is_asked_of_the_ruby_that_runs_it
    installed_ruby
    run_env("recorder")

    refute @runner.asked.first.last.key?("PATH")
  end

  # Ruby 4.1's bundle, rake, and gem have a .bat file beside them too.
  def test_ruby_4_1_s_scripts_with_a_batch_file_beside_them_start_through_ruby
    ruby = installed_ruby
    %w[bundle bundle.bat].each { |name| File.write(File.join(ruby, "bin", name), "") }
    run_env("bundle", "exec", "rake")

    assert_equal %w[ruby -S bundle exec rake], @runner.streamed.last.first
  end

  # A folder with no ruby.exe, as before bin/setup, would leave the command
  # on Ruby 4.0 unseen; this says so and runs nothing.
  def test_a_ruby_4_1_that_is_not_installed_stops_it_before_the_command
    ruby = installed_ruby
    File.delete(File.join(ruby, "bin", "ruby.exe"))

    assert_equal 1, run_env("recorder")
    assert_includes @err.string, "windows-env: Ruby 4.1 is not installed in #{ruby}; run bin/setup."
    assert_empty @runner.streamed
  end

  # mise.ruby40.toml empties it, and off Windows mise.toml does: the
  # command runs on the Ruby that runs windows-env.
  def test_with_no_folder_for_ruby_4_1_path_stays_as_it_is
    @env["FERRO_WINDOWS_RUBY"] = ""
    run_env("recorder")

    refute added.key?("PATH")
  end

  private def installed_ruby
    ruby = File.join(@dir, "mise/installs/http-outfit-ruby/0.5.0")
    FileUtils.mkdir_p(File.join(ruby, "bin"))
    File.write(File.join(ruby, "bin", "ruby.exe"), "")
    @env["FERRO_WINDOWS_RUBY"] = ruby
    ruby
  end

  # clang's arguments target MinGW at Ruby's own MSYS2, with libclang from
  # the wheel setup installs and forward slashes as Ruby prints them. The
  # wheel has none of the headers a full LLVM has beside libclang, so clang
  # also gets the resource folder ClangHeaders unpacks, which keeps bindgen
  # from asking another clang on PATH for its headers.
  def test_bindgen_gets_ruby_s_msys2_the_wheel_s_libclang_and_clang_s_own_headers
    status = run_env("recorder")

    assert_equal 0, status, @err.string
    assert_equal "--target=x86_64-pc-windows-gnu --sysroot=#{@sysroot} -D__AVX512VLFP16INTRIN_H " \
      "-D__AVX512FP16INTRIN_H -resource-dir=#{@resource}", added["BINDGEN_EXTRA_CLANG_ARGS"]
    assert_equal @libclang, added["LIBCLANG_PATH"]
  end

  # CI's Windows jobs write what --bindgen prints into GITHUB_ENV, so they
  # give bindgen what a command run through it gets.
  def test_bindgen_prints_the_variables_a_command_gets_as_github_env_lines
    run_env("recorder")
    out = StringIO.new
    status = WindowsEnv.new(checkout: @dir, env: @env, runner: @runner, err: StringIO.new, out:).call(["--bindgen"])

    assert_equal 0, status
    assert_equal added.slice("BINDGEN_EXTRA_CLANG_ARGS", "LIBCLANG_PATH").map { |name, value| "#{name}=#{value}\n" }.join,
      out.string
    assert_empty @runner.streamed.drop(1)
  end

  # Ruby on Windows writes text with CRLF, and the CR would end up in each
  # value GitHub Actions reads, so --bindgen writes its file in binary.
  def test_bindgen_writes_lines_that_end_in_lf_alone_on_windows
    Tempfile.create("bindgen") do |file|
      file.close
      File.open(file.path, "w") do |out|
        WindowsEnv.new(checkout: @dir, env: @env, runner: @runner, err: StringIO.new, out:).call(["--bindgen"])
      end

      refute_includes File.binread(file.path), "\r"
    end
  end

  def test_bindgen_says_what_is_missing_and_fails
    File.delete(File.join(@resource, "include/stddef.h"))
    err = StringIO.new
    status = WindowsEnv.new(checkout: @dir, env: @env, runner: @runner, err:, out: StringIO.new).call(["--bindgen"])

    assert_equal 1, status
    assert_includes err.string, "no clang headers (stddef.h)"
  end

  # Every Windows step of ci.yml that points bindgen at Ruby's headers
  # does it through --bindgen, so CI and the build machines give bindgen
  # one setup.
  def test_ci_s_windows_jobs_point_bindgen_through_windows_env
    bindgen_jobs.each do |job, steps|
      step = steps.find { |each| each.fetch("name", "").start_with?(BINDGEN_STEP) }

      assert_includes step.fetch("run"), %(bin/windows-env --bindgen >> "$GITHUB_ENV"), job
    end
  end

  # --bindgen asks the Ruby on PATH where RubyInstaller's MSYS2 is, which
  # only RubyInstaller's Ruby answers, so it runs before Ruby 4.1, Outfit's
  # build, is first on PATH.
  def test_ci_s_windows_jobs_point_bindgen_before_ruby_4_1_is_first_on_path
    bindgen_jobs.each do |job, steps|
      names = steps.map { |step| step.fetch("name", "") }
      bindgen = names.index { |name| name.start_with?(BINDGEN_STEP) }
      ruby41 = names.index("Put Ruby 4.1 first on PATH")

      assert_operator bindgen, :<, ruby41, job if ruby41
    end
  end

  # What the name of each step that points bindgen at Ruby's headers starts
  # with.
  BINDGEN_STEP = "Point bindgen at Ruby's MSYS2 headers"

  # The steps of each job of ci.yml that has such a step, by the job.
  private def bindgen_jobs
    jobs = YAML.safe_load_file(File.join(ROOT, ".github/workflows/ci.yml")).fetch("jobs")
    found = jobs.transform_values { |job| job.fetch("steps", []) }
      .select { |_, steps| steps.any? { |step| step.fetch("name", "").start_with?(BINDGEN_STEP) } }
    assert_equal %w[gate options precompiled], found.keys.sort
    found
  end

  def test_ruby_and_python_are_asked_from_the_checkout
    run_env("recorder")
    ruby, python = @runner.asked

    assert_equal ["ruby", "-e", WindowsEnv::SYSROOT], ruby[0]
    assert_includes ruby[0].last, "msys2_installation"
    assert_equal ["python", "-c", WindowsEnv::LIBCLANG], python[0]
    assert_includes python[0].last, "clang.__file__"
    assert_equal [@dir, @dir], [ruby[1], python[1]]
  end

  # A Ruby with no MSYS2 beside it, or a Python without the wheel, would
  # fail deep in a build script; this says which, in the order a build
  # needs them.
  def test_missing_c_headers_libclang_or_clang_s_headers_stop_it_before_the_command
    File.delete(File.join(@sysroot, "include/stdio.h"))

    refute_equal 0, run_env("recorder")
    assert_includes @err.string, "windows-env: no C headers (stdio.h) in #{@sysroot}/include, Ruby's MSYS2; run bin/setup."
    assert_empty @runner.streamed

    File.write(File.join(@sysroot, "include/stdio.h"), "")
    File.delete(File.join(@libclang, "libclang.dll"))

    refute_equal 0, run_env("recorder")
    assert_includes @err.string, "windows-env: no libclang.dll in #{@libclang}; run bin/setup."
    assert_empty @runner.streamed

    File.write(File.join(@libclang, "libclang.dll"), "")
    File.delete(File.join(@resource, "include/stddef.h"))

    refute_equal 0, run_env("recorder")
    assert_includes @err.string, "windows-env: no clang headers (stddef.h) in #{@resource}/include; run bin/setup."
    assert_empty @runner.streamed
  end

  # RubyInstaller finds an MSYS2 by MSYS2_PATH, beside Ruby, at C:\msys64,
  # in the registry, or as a PATH entry that is an MSYS2's root, and mise's
  # Ruby is beside none. Where PATH leads to an MSYS2 with the UCRT64
  # compiler, as an MSYS2's own bash does, Ruby gets it.
  def test_ruby_finds_the_msys2_that_path_leads_to_when_it_has_the_ucrt64_compiler
    status = run_env("recorder")

    assert_equal 0, status, @err.string
    assert_equal({ "MSYS2_PATH" => @msys }, @runner.asked.first.last)
    assert_equal @msys, added["MSYS2_PATH"]
  end

  def test_the_msys2_may_be_found_by_its_ucrt64_folder_or_a_windows_spelling_and_the_first_with_the_compiler_wins
    git = File.join(@dir, "Git")
    FileUtils.mkdir_p(File.join(git, "usr/bin"))
    @env["PATH"] = [File.join(git, "usr/bin"), windows(File.join(@msys, "ucrt64/bin"))].join(File::PATH_SEPARATOR)
    run_env("recorder")

    assert_equal @msys, added["MSYS2_PATH"]
  end

  # Git for Windows' usr/bin is an MSYS2's with no compiler, and an
  # MSYS2_PATH of your own names the MSYS2 you chose.
  def test_ruby_keeps_its_own_lookup_without_that_compiler_or_with_msys2_path_set
    File.delete(File.join(@msys, "ucrt64/bin/gcc.exe"))
    status = run_env("recorder")

    assert_equal 0, status, @err.string
    assert_empty @runner.asked.first.last
    refute added.key?("MSYS2_PATH")

    @env["MSYS2_PATH"] = "D:/msys64"
    File.write(File.join(@msys, "ucrt64/bin/gcc.exe"), "")
    run_env("recorder")

    assert_empty @runner.asked.last.last
    refute added.key?("MSYS2_PATH")
  end

  # mise.toml's [env] sets MSYS2_PATH to nothing off Windows,
  # which is as good as unset.
  def test_an_empty_msys2_path_is_unset
    @env["MSYS2_PATH"] = ""
    run_env("recorder")

    assert_equal @msys, added["MSYS2_PATH"]
  end

  # A Ruby that finds no MSYS2 says so itself, and nothing runs after it.
  def test_a_ruby_that_finds_no_msys2_stops_it_before_the_command
    @runner.answer("ruby", error: "MSYS2 could not be found\n", status: 1)
    status = run_env("recorder")

    assert_equal 1, status
    assert_includes @err.string, "windows-env: MSYS2 could not be found"
    refute_includes @err.string, "no C headers"
    assert_empty @runner.streamed
  end

  def test_a_python_that_fails_with_no_message_says_which_program_and_status
    @runner.answer("python", status: 9)
    status = run_env("recorder")

    assert_equal 1, status
    assert_includes @err.string, "windows-env: python failed with status 9"
    assert_empty @runner.streamed
  end

  def test_the_command_s_status_is_its_own
    @runner.status = 5

    assert_equal 5, run_env("failing")
  end

  def test_with_no_command_it_says_how_to_use_it_and_runs_nothing
    status = run_env

    assert_equal 2, status
    assert_equal "usage: bin/windows-env COMMAND [ARGUMENT...] | --bindgen\n", @err.string
    assert_empty @runner.asked
    assert_empty @runner.streamed
  end

  # The mode the commit records, since a Windows checkout records none.
  def test_it_is_tracked_as_executable
    listed, status = Open3.capture2("git", "ls-tree", "HEAD", "--", "bin/windows-env", chdir: ROOT)

    assert_predicate status, :success?
    assert_match(/\A100755 /, listed)
  end
end
