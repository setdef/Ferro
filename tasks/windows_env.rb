# frozen_string_literal: true

require_relative "clang_headers"
require_relative "setup"
require_relative "windows_ruby"

# Runs a command on Windows on Ruby 4.1, with what Rust needs to build
# Ferro's gems for it, as CI's Windows job sets it
# (.github/workflows/ci.yml): tasks/setup.rb runs bundle install through
# it, and .githooks/pre-push the gate
# (docs/contributors/design/setup.md). Adapted from Tokra's
# tasks/windows_env.rb (setdef/Tokra, plan 074).
#
# mise.toml names the folder of Ruby 4.1, which tasks/windows_ruby.rb
# builds, in FERRO_WINDOWS_RUBY, and the command runs with it first on
# PATH, and then the MSYS2 the gems compile with, its compiler's folder
# and its usr/bin, where make is. Where FERRO_WINDOWS_RUBY is empty, as
# under mise.ruby40.toml, the command runs on mise's Ruby 4.0, which runs
# this, and which finds the MSYS2 itself.
#
# Both Rubies are MinGW builds, and rb-sys refuses to build one with
# Rust's MSVC target, so Cargo runs the GNU host toolchain of mise.toml's
# Rust, which tasks/setup.rb installs. bindgen parses Ruby's
# headers with clang targeting MinGW, against the MSYS2 tree Ruby builds
# gems with, and loads libclang from the PyPI wheel tasks/setup.rb
# installs into mise's Python, with clang's own headers from
# ClangHeaders. The two AVX-512 defines are CI's: they keep clang from
# parsing intrinsics headers bindgen cannot handle (rust-bindgen #2500).
#
# RubyInstaller looks for its MSYS2 in MSYS2_PATH, beside Ruby, at
# C:\msys64, in the registry, and among PATH's entries for an MSYS2's
# root. Under mise, MSYS2_PATH names the MSYS2 that mise installs
# (docs/contributors/design/setup.md, "The Ruby pins"). When it is unset,
# as for a Ruby of your own, and PATH leads to an MSYS2 (an entry that is
# its usr/bin or its ucrt64/bin, as in an MSYS2's own bash) with the
# UCRT64 compiler, Ruby builds gems with that one. Git for Windows'
# usr/bin is an MSYS2's too, with no compiler, so there Ruby keeps its own
# lookup.
#
# === Example
#
#   exit WindowsEnv.new(checkout: Dir.pwd).call(%w[bundle exec rake])
class WindowsEnv
  # Why the environment could not be worked out.
  class Failure < StandardError; end

  # Cargo's target, where Rust's own host is the MSVC one.
  TARGET = "x86_64-pc-windows-gnu"

  # Prints where RubyInstaller's MSYS2 is, as it finds it: the MSYS2 and
  # the MinGW prefix inside it.
  SYSROOT = "m = RubyInstaller::Runtime.msys2_installation; print File.join(m.msys_path, m.mingw_prefix)"

  # Prints where the libclang wheel keeps libclang.
  LIBCLANG = 'import clang, os; print(os.path.join(os.path.dirname(clang.__file__), "native"))'

  USAGE = "usage: bin/windows-env COMMAND [ARGUMENT...] | --bindgen"

  # The argument that prints bindgen's variables instead of running a
  # command (#bindgen).
  BINDGEN = "--bindgen"

  # [checkout] The repository's folder, whose mise.toml pins the Rust.
  # [env] The environment to read (PATH, MSYS2_PATH, and ClangHeaders').
  # [runner] What runs ruby, python, and the command: a Setup::Shell, or
  #          whatever answers #capture_separately and #stream.
  # [err] Where it says what is wrong.
  # [out] Where --bindgen prints.
  def initialize(checkout:, env: ENV, runner: Setup::Shell.new(env: {}), err: $stderr, out: $stdout)
    @checkout = checkout
    @env = env
    @runner = runner
    @err = err
    @out = out
  end

  # Runs +argv+ in the current folder with #environment added, and
  # returns its exit status; 2 for no command, and 1 where #environment
  # fails.
  def call(argv)
    if argv.empty?
      @err.puts USAGE
      return 2
    end
    return print_bindgen if argv == [BINDGEN]

    env = environment
    @runner.stream(*launched(argv, env), chdir: Dir.pwd, env:)
  rescue Failure => e
    @err.puts "windows-env: #{e.message}"
    1
  end

  # The variables to add to the environment of the command: the Rust
  # toolchain, bindgen's clang arguments, and libclang's folder, worked
  # out each time, with MSYS2_PATH where Ruby needs it, and PATH where the
  # command runs on Ruby 4.1. Raises Failure where Ruby 4.1 is not built,
  # where Ruby finds no MSYS2, and where the C headers, libclang, or clang's
  # headers are missing.
  def environment
    added = msys2_env
    sysroot = asked_of("ruby", "-e", SYSROOT, env: added.dup)
    ruby = ruby41
    if ruby
      added["PATH"] = path_with(ruby, sysroot)
      # rb-sys's build script runs again when RUBY changes, not PATH, and
      # each Ruby 4.1 has a folder of its own, so a target folder that
      # compiled against another Ruby binds this one's headers again.
      added["RUBY"] = File.join(ruby, "bin", "ruby.exe")
    end
    added.merge("RUSTUP_TOOLCHAIN" => "#{rust}-#{TARGET}", **bindgen(sysroot))
  end

  # What bindgen reads, for the MSYS2 whose MinGW prefix is +sysroot+:
  # clang's arguments, which target MinGW, read that MSYS2's headers, and
  # take clang's own headers from the resource folder ClangHeaders
  # unpacks, and libclang's folder, the wheel's. The resource folder is
  # given because bindgen otherwise asks the first clang on PATH for its
  # headers, and a clang of another version, such as llvm-mingw's, gives
  # headers this libclang can't parse. CI's Windows jobs read the same
  # variables through --bindgen (.github/workflows/ci.yml), so the build
  # machines and CI give bindgen one setup. The two AVX-512 defines keep
  # clang from parsing intrinsics headers bindgen cannot handle
  # (rust-bindgen #2500).
  def bindgen(sysroot = asked_of("ruby", "-e", SYSROOT, env: msys2_env))
    libclang = asked_of("python", "-c", LIBCLANG)
    resource = File.expand_path(ClangHeaders.directory(@env))
    expect(File.join(sysroot, "include", "stdio.h"), "no C headers (stdio.h) in #{sysroot}/include, Ruby's MSYS2; run bin/setup.")
    expect(File.join(libclang, "libclang.dll"), "no libclang.dll in #{libclang}; run bin/setup.")
    expect(File.join(resource, "include", "stddef.h"), "no clang headers (stddef.h) in #{resource}/include; run bin/setup.")
    {
      "BINDGEN_EXTRA_CLANG_ARGS" => "--target=#{TARGET} --sysroot=#{sysroot} -D__AVX512VLFP16INTRIN_H -D__AVX512FP16INTRIN_H -resource-dir=#{resource}",
      "LIBCLANG_PATH" => libclang,
    }
  end

  # Prints #bindgen's variables, one NAME=value line each, as GitHub
  # Actions reads them from a file named in GITHUB_ENV, and returns 0; 1
  # where #bindgen fails. Each line ends in LF alone: Ruby on Windows
  # writes text as CRLF, and the CR would end each value.
  private def print_bindgen
    lines = bindgen.map { |name, value| "#{name}=#{value}\n" }.join
    @out.binmode
    @out.write(lines)
    0
  rescue Failure => e
    @err.puts "windows-env: #{e.message}"
    1
  end

  # The MSYS2_PATH Ruby needs to find its MSYS2, where #msys2_path finds
  # one.
  private def msys2_env
    msys2 = msys2_path
    msys2 ? { "MSYS2_PATH" => msys2 } : {}
  end

  # +argv+, started through Ruby where its program is a Ruby script with a
  # batch file beside it, as RubyInstaller's bundle, rake, and gem are.
  # Windows starts a batch file through cmd.exe, which reads | & < > ^ and %
  # in an argument as its own, so a Rake filter such as N=/a|b/ ran a
  # program named b. Ruby starts the script itself, as Beside's commands do.
  private def launched(argv, env)
    program = argv.first
    return argv unless search_path(env).any? { |dir| File.file?(File.join(dir, program)) && File.file?(File.join(dir, "#{program}.bat")) }

    ["ruby", "-S", *argv]
  end

  private def search_path(env)
    env.fetch("PATH") { @env["PATH"] }.to_s.split(File::PATH_SEPARATOR).map { |entry| entry.tr("\\", "/") }
  end

  # The folder of Ruby 4.1 that FERRO_WINDOWS_RUBY names, or nil where it
  # names none. Raises Failure where its build has not finished.
  private def ruby41
    folder = @env["FERRO_WINDOWS_RUBY"].to_s.tr("\\", "/")
    return if folder.empty?
    raise Failure, "Ruby 4.1 is not built in #{folder}; run bin/setup." unless File.file?(File.join(folder, WindowsRuby::DONE))

    folder
  end

  # PATH with Ruby 4.1's programs first, and then those of the MSYS2 whose
  # MinGW prefix is +sysroot+.
  private def path_with(ruby, sysroot)
    [File.join(ruby, "bin"), File.join(sysroot, "bin"), File.join(File.dirname(sysroot), "usr", "bin"), *@env["PATH"].to_s.split(File::PATH_SEPARATOR)]
      .join(File::PATH_SEPARATOR)
  end

  private def rust
    File.read(File.join(@checkout, "mise.toml"))[/^rust = "([^"]*)"/, 1]
  end

  # The MSYS2 for Ruby to find through MSYS2_PATH: none where one is set,
  # or where none that PATH leads to has the UCRT64 compiler.
  private def msys2_path
    return unless @env["MSYS2_PATH"].to_s.empty?

    @env["PATH"].to_s.split(File::PATH_SEPARATOR).filter_map { |entry|
      entry.tr("\\", "/")[%r{\A(.+)/(?:usr|ucrt64)/bin/?\z}i, 1]
    }.find { |root| File.file?(File.join(root, "ucrt64", "bin", "gcc.exe")) }
  end

  # What +argv+ prints, as a path with forward slashes, as ci.yml writes
  # them.
  private def asked_of(*argv, env: {})
    answer = @runner.capture_separately(*argv, chdir: @checkout, env:)
    unless answer.status.zero?
      message = answer.error.strip
      raise Failure, message.empty? ? "#{argv.first} failed with status #{answer.status}" : message
    end

    answer.output.strip.tr("\\", "/")
  end

  private def expect(file, message)
    raise Failure, message unless File.file?(file)
  end
end
