# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"
require "tmpdir"

# Reading a spec, and writing it back as KDL (usage-lib 7.6.0
# src/spec/mod.rs).
class TestSpec < Minitest::Test
  include UsageSuite

  # SPDX-SnippetBegin
  # SPDX-SnippetCopyrightText: 2025 Jeff Dickey
  # SPDX-License-Identifier: MIT
  # SPDX-SnippetComment: test_display and test_repository_round_trips from
  #   usage-lib 7.6.0 src/spec/mod.rs:1747-1802

  def test_display
    spec = spec(<<~KDL)
      name "Usage CLI"
      bin "usage"
      arg "arg1"
      flag "-f --force" global=#true
      cmd "config" {
        cmd "set" {
          arg "key" help="Key to set"
          arg "value"
        }
      }
      complete "file" run="ls" descriptions=#true
    KDL

    assert_equal <<~KDL, spec.to_s
      name "Usage CLI"
      bin usage
      flag "-f --force" global=#true
      arg <arg1>
      complete file run=ls descriptions=#true
      cmd config {
          cmd set {
              arg <key> help="Key to set"
              arg <value>
          }
      }
    KDL
  end

  def test_repository_round_trips
    spec = spec(<<~KDL)
      bin "mise"
      repository "https://github.com/jdx/mise"
      source_code_link_template "https://github.com/jdx/mise/blob/main/src/cli/{{path}}.rs"
    KDL

    assert_equal <<~KDL, spec.to_s
      name mise
      bin mise
      source_code_link_template "https://github.com/jdx/mise/blob/main/src/cli/{{path}}.rs"
      repository "https://github.com/jdx/mise"
    KDL
  end

  # SPDX-SnippetEnd

  def test_the_examples_in_the_documentation
    spec = spec(<<~KDL)
      bin "mycli"
      flag "-v --verbose"
      arg "<file>"
    KDL

    assert_equal "name mycli\nbin mycli\nflag \"-v --verbose\"\narg <file>\n", spec.to_s
    assert_equal "name mycli\nbin mycli\n", spec(%(bin "mycli")).to_s
  end

  def test_written_kdl_reads_back_the_same
    proof = spec(File.read(File.join(FIXTURES, "proof.usage.kdl")))

    assert_equal proof.to_s, spec(proof.to_s).to_s
  end

  # SPDX-SnippetBegin
  # SPDX-SnippetCopyrightText: 2025 Jeff Dickey
  # SPDX-License-Identifier: MIT
  # SPDX-SnippetComment: the tests of usage-lib 7.6.0 src/spec/env.rs:155-256,
  #   through what a Spec writes as KDL

  def test_an_env_node_is_written_back_as_kdl
    spec = spec(<<~KDL)
      name "ex"
      env "EX_HOME" help="Where ex keeps its state" hide=#true
      cmd "run" {
          env "TOOL_HOME" help="Sessions" long_help="More" default_note="~/.tool" deprecated="Use EX_HOME"
      }
    KDL
    kdl = spec.to_s

    assert_includes kdl, %(env EX_HOME help="Where ex keeps its state" hide=#true)
    assert_includes kdl, %(env TOOL_HOME help=Sessions long_help=More default_note="~/.tool" deprecated="Use EX_HOME")
    assert_equal kdl, spec(kdl).to_s
  end

  def test_an_include_adds_to_the_variables_rather_than_replacing_them
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "common.usage.kdl"), %(env "EX_CACHE" help="Shared"\nenv "EX_HOME" help="From the include"\n))
      root = File.join(dir, "ex.usage.kdl")
      File.write(root, %(bin "ex"\nenv "EX_HOME" help="From the host"\nenv "EX_LOG"\ninclude file="./common.usage.kdl"\n))

      declared = U::Spec.parse_file(root).to_s.scan(/^env (\S+)(?: help=(.*))?$/)

      assert_equal [["EX_LOG", nil], ["EX_CACHE", "Shared"], ["EX_HOME", '"From the include"']], declared
    end
  end

  def test_an_env_node_is_refused_for_what_it_does_not_understand
    [
      [%(cmd "a" {\n    env "X" bogus="y"\n}\n), "unsupported env key bogus"],
      [%(cmd "a" {\n    env ""\n}\n), "not an environment variable name"],
      [%(cmd "a" {\n    env "A=B"\n}\n), "not an environment variable name"],
      [%(cmd "a" {\n    env "X" {\n        help "y"\n    }\n}\n), "not child nodes"],
      [%(cmd "a" {\n    env\n}\n), ""],
    ].each do |text, needle|
      error = assert_raises(U::Error::UsageErr) { spec(%(name "ex"\n#{text})) }

      assert_includes error.debug, needle, text
    end
  end

  # SPDX-SnippetEnd

  def test_debug_is_rusts
    debug = spec(%(bin "mycli")).debug

    assert debug.start_with?("Spec { name: \"mycli\", bin: \"mycli\", cmd: SpecCommand {"), debug
  end

  def test_a_spec_read_is_the_callers_own_and_copies_as_clone_does
    spec = spec(%(bin "mycli"))

    refute_predicate spec, :frozen?
    copy = spec.dup

    refute_same spec, copy
    assert_equal spec.to_s, copy.to_s
    assert_predicate spec.freeze.clone, :frozen?
    refute_predicate spec.clone(freeze: false), :frozen?
    assert Ractor.shareable?(spec)
  end

  # usage-lib 7.6.0 src/spec/mod.rs:592-604: a program that names a view's bin
  # or id selects that view, and the spec's own name and bin select none.
  def test_a_program_name_selects_the_view_it_names
    spec = spec(%(name "Tool"\nbin "tool"\ncmd "plugin"\nview "plug" root="plugin"\nview "ext" bin="tool-ext" root="plugin"\n))

    assert_equal "plug", spec.view_for_program("plug")
    assert_equal "plug", spec.view_for_program("/usr/bin/plug")
    assert_equal "ext", spec.view_for_program("tool-ext")
    assert_nil spec.view_for_program("tool")
    assert_nil spec.view_for_program("other")
  end

  def test_no_spec_is_made_but_by_usage
    assert_raises(NoMethodError) { U::Spec.new }
    assert_raises(NoMethodError) { U::Spec.allocate }
    error = assert_raises(TypeError) { Class.instance_method(:allocate).bind_call(U::Spec).name }

    assert_equal "uninitialized Ferro::UsageLib::Spec", error.message
  end

  def test_text_that_is_not_kdl_raises_kdl_error
    error = assert_raises(U::Error::UsageErr::KdlError) { spec("flag {") }

    assert error.message.start_with?("Failed to parse KDL document"), error.message
    assert_equal [nil], error.deconstruct
    assert error.debug.start_with?("KdlError("), error.debug
    assert_raises(TypeError) { U::Error::UsageErr::KdlError.new(nil) }
  end

  def test_a_spec_with_a_mistake_points_at_it
    error = assert_raises(U::Error::UsageErr::InvalidInput) { spec(%(flag "--a" var_min="x")) }
    message, span, source = error.deconstruct

    assert_equal "Invalid usage config", error.message
    assert_kind_of String, message
    assert_kind_of U::Miette::SourceSpan, span
    assert_kind_of U::Miette::NamedSource, source
    assert_includes source.inner, "var_min"
  end

  def test_parse_file_names_the_bin_after_the_file
    Dir.mktmpdir do |dir|
      path = File.join(dir, "mycli.usage.kdl")
      File.write(path, %(flag "-v --verbose"\n))

      assert_includes U::Spec.parse_file(path).to_s, "bin mycli.usage.kdl"
      assert_includes U::Spec.parse_file(Pathname(path)).to_s, "bin mycli.usage.kdl"
      sources = U::Spec.parse_file(path).sources

      assert_equal [Encoding::UTF_8], sources.map(&:encoding)
      assert_equal "mycli.usage.kdl", File.basename(sources.first)
    end
  end

  def test_parse_file_of_a_missing_file_raises_file_error
    error = assert_raises(U::Error::UsageErr::FileError) { U::Spec.parse_file("/nonexistent/x.kdl") }
    io_error, path = error.deconstruct

    assert_equal "/nonexistent/x.kdl", path
    assert_includes error.message, "File: /nonexistent/x.kdl"
    assert(io_error.is_a?(SystemCallError) || io_error.is_a?(IOError))
  end

  def test_a_file_error_keeps_the_bytes_of_a_utf8_path
    path = File.join(Dir.tmpdir, "caf\u00e9-missing.kdl")
    error = assert_raises(U::Error::UsageErr::FileError) { U::Spec.parse_file(path) }
    given = error.deconstruct.last

    assert_equal path.bytes, given.bytes
    assert_equal Encoding.find("filesystem"), given.encoding
  end

  # `UsageErr::FileError`'s path is a `PathBuf` (usage-lib 7.6.0
  # src/error.rs:100). Where names are bytes (Unix) the error keeps them, in
  # the String `Dir` gives for the same name; elsewhere a name is text, so
  # the binary String of a name that is not UTF-8 is refused as magnus refuses
  # any String of another encoding for a `PathBuf`, while a `FileError` built
  # from one keeps its bytes.
  def test_a_file_error_keeps_the_bytes_of_a_path_that_is_not_utf8
    path = File.join(Dir.tmpdir.b, "bad\xFF.kdl".b)
    if Gem.win_platform?
      error = assert_raises(EncodingError) { U::Spec.parse_file(path) }

      assert_equal "expected utf-8, got ASCII-8BIT", error.message
      rebuilt = U::Error::UsageErr::FileError.new(IOError.new("x"), path).deconstruct.last

      assert_equal path.bytes, rebuilt.bytes
    else
      assert_keeps_the_bytes_of(path)
    end
  end

  private def assert_keeps_the_bytes_of(path)
    error = assert_raises(U::Error::UsageErr::FileError) { U::Spec.parse_file(path) }
    io_error, given = error.deconstruct

    assert_equal path.bytes, given.bytes
    assert_equal Encoding.find("filesystem"), given.encoding
    refute_predicate given, :valid_encoding?
    assert_predicate given, :frozen?
    assert_includes error.debug, "bad\\xFF.kdl"
    rebuilt = U::Error::UsageErr::FileError.new(io_error, path)

    assert_equal given.bytes, rebuilt.deconstruct.last.bytes
    assert_includes rebuilt.debug, "bad\\xFF.kdl"
  end

  # A name the filesystem refuses (macOS refuses one that is not UTF-8) can't
  # be listed, so the test lists the first of these it can make.
  def test_a_file_errors_path_is_the_string_dir_gives_for_that_name
    Dir.mktmpdir do |dir|
      listed = Dir.children(dir_with_entry(dir, ["bad\xFF".b, "caf\u00e9".b])).first
      error = assert_raises(U::Error::UsageErr::FileError) { U::Spec.parse_file(File.join(dir, listed)) }
      given = error.deconstruct.last

      assert_equal File.join(dir, listed).bytes, given.bytes
      assert_equal listed.encoding, given.encoding
    end
  end

  # +dir+ once it holds an entry named the first of +names+ that the
  # filesystem accepts.
  private def dir_with_entry(dir, names)
    names.each do |name|
      Dir.mkdir(File.join(dir.b, name))
      return dir
    rescue SystemCallError
      next
    end
    flunk "the filesystem refused every name"
  end

  def test_parse_script_reads_the_usage_comments
    script = "#!/usr/bin/env bash\n#USAGE bin \"tool\"\n#USAGE flag \"--force\"\necho hi\n"

    assert_includes U::Spec.parse_script_str(script).to_s, "flag --force"
    Dir.mktmpdir do |dir|
      path = File.join(dir, "tool.sh")
      File.write(path, script)

      assert_includes U::Spec.parse_script(path).to_s, "flag --force"
    end
  end

  def test_parse_str_with_path_reads_text_as_if_from_a_file
    assert_includes U::Spec.parse_str_with_path(%(bin "x"), "spec.kdl").to_s, "bin x"
    assert_includes U::Spec.parse_str_with_path_and_env(%(bin "x"), "spec.kdl", { "A" => "1" }).to_s, "bin x"
  end

  def test_text_must_be_a_string_that_reads_as_utf8
    assert_raises(TypeError) { U::Spec.from_str(1) }
    assert_raises(EncodingError) { U::Spec.from_str((+"bin \"\xFF\"").force_encoding(Encoding::UTF_8)) }
    assert_includes U::Spec.from_str((+"bin \"caf\xE9\"").force_encoding(Encoding::ISO_8859_1)).to_s, "café"
  end

  # Every read of a spec runs without the GVL, since it may read files and
  # run a mount's command (UsageSuite#releases_during).
  def test_every_read_of_a_spec_releases_the_gvl
    text = %(bin "ex"\nflag "--shared"\n)
    Dir.mktmpdir do |dir|
      file = File.join(dir, "ex.usage.kdl")
      File.write(file, text)
      script = File.join(dir, "ex.sh")
      File.write(script, "#!/usr/bin/env bash\n#USAGE bin \"ex\"\n#USAGE flag \"--shared\"\n")
      {
        from_str: [text],
        parse_file: [file],
        parse_script: [script],
        parse_script_str: [File.read(script)],
        parse_str_with_path: [text, file],
        parse_str_with_path_and_env: [text, file, { "A" => "1" }],
      }.each do |reader, arguments|
        spec = assert_released(reader) { U::Spec.public_send(reader, *arguments) }

        assert_equal ["shared"], spec.cmd.flags.map(&:name), reader
      end
    end
    assert_includes assert_released("parse_spec") { silence_deprecation { U::Spec.parse_spec(text) } }.to_s, "flag --shared"
  end

  # A call that keeps the lock releases none, so the helper sees no release
  # and does not wait for one.
  def test_a_call_that_keeps_the_lock_releases_none
    spec = spec(%(bin "ex"\n))
    released, debug = releases_during { spec.debug }

    assert_equal 0, released
    assert_includes debug, "Spec"
  end

  private def silence_deprecation
    deprecated = Warning[:deprecated]
    Warning[:deprecated] = false
    yield
  ensure
    Warning[:deprecated] = deprecated
  end

  # An included file that is a pipe blocks usage's read until another
  # process writes it, so the read lasts until a command of ours writes,
  # which the include walk must leave alone: a pipe gives its bytes to one
  # reader (include_cycle.rs). A process writes it, not a Ruby thread. The
  # writer holds the pipe open for a second after it writes, so the read
  # lasts until it closes: on macOS under load, a reader still waking in
  # open(2) when a writer has already written and closed a FIFO finds no
  # writer and blocks for good (seen on CI, and in 2 of 150 runs of this
  # test beside five others).
  def test_reading_a_spec_reads_an_included_pipe_whole
    Dir.mktmpdir do |dir|
      source = SlowFile.for(Gem.win_platform?, dir, %(flag "--shared"))
      spec = U::Spec.parse_str_with_path(%(bin "ex"\ninclude file=#{source.path.dump}\n), File.join(dir, "ex.usage.kdl"))
      source.wait

      assert_equal ["shared"], spec.cmd.flags.map(&:name)
    end
  end

  # A file another process writes slowly: +text+, then a second's wait
  # before it closes. Unix has FIFOs; Windows has none, and a named pipe
  # whose server PowerShell runs blocks a read the same way, closing at the
  # end of its second, which Rust reads as the end of the file.
  class SlowFile
    def self.for(windows, dir, text)
      windows ? NamedPipe.new(text) : Fifo.new(dir, text)
    end

    attr_reader :path

    # Waits for the writer to finish.
    def wait
      Process.wait(@writer)
    end

    # A FIFO in +dir+, whose open blocks a reader until the writer opens it.
    class Fifo < SlowFile
      def initialize(dir, text)
        super()
        @path = File.join(dir, "shared.kdl")
        File.mkfifo(@path)
        @writer = Process.spawn("sh", "-c", %({ printf '%s' "$2"; sleep 1; } > "$1"), "sh", @path, text)
      end
    end

    # A Windows named pipe, whose read blocks until its server writes. The
    # server says "ready" once the pipe exists, so usage never opens a path
    # that is not there yet, and shows no progress, which PowerShell would
    # write to standard error as CLIXML.
    class NamedPipe < SlowFile
      def initialize(text)
        super()
        name = "ferro-usage-#{Process.pid}-#{rand(1 << 32)}"
        @path = "\\\\.\\pipe\\#{name}"
        server = <<~POWERSHELL
          $ProgressPreference = 'SilentlyContinue'
          $pipe = New-Object System.IO.Pipes.NamedPipeServerStream('#{name}', [System.IO.Pipes.PipeDirection]::Out)
          [Console]::Out.WriteLine('ready')
          [Console]::Out.Flush()
          $pipe.WaitForConnection()
          $bytes = [System.Text.Encoding]::UTF8.GetBytes('#{text}')
          $pipe.Write($bytes, 0, $bytes.Length)
          $pipe.Flush()
          Start-Sleep -Seconds 1
          $pipe.Dispose()
        POWERSHELL
        reader, output = IO.pipe
        command = [server.encode(Encoding::UTF_16LE)].pack("m0")
        @writer = Process.spawn("powershell", "-NoProfile", "-NonInteractive", "-EncodedCommand", command, out: output)
        output.close
        line = reader.gets
        reader.close
        raise "the named pipe's server did not start: #{line.inspect}" unless line&.chomp == "ready"
      end
    end
  end

  def test_is_true_and_is_false
    assert U::Spec.is_true(true)
    refute U::Spec.is_true(false)
    assert U::Spec.is_false(false)
    refute U::Spec.is_false(true)
  end
end
