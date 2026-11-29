# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"
require "tmpdir"

# Reading a spec, and writing it back as KDL (usage-lib 7.4.1
# src/spec/mod.rs).
class TestSpec < Minitest::Test
  include UsageSuite

  # SPDX-SnippetBegin
  # SPDX-SnippetCopyrightText: 2025 Jeff Dickey
  # SPDX-License-Identifier: MIT
  # SPDX-SnippetComment: test_display and test_repository_round_trips from
  #   usage-lib 7.4.1 src/spec/mod.rs:1742-1797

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

  def test_no_spec_is_made_but_by_usage
    assert_raises(NoMethodError) { U::Spec.new }
    assert_raises(NoMethodError) { U::Spec.allocate }
    error = assert_raises(TypeError) { Class.instance_method(:allocate).bind_call(U::Spec).name }

    assert_equal "uninitialized Ferro::Usage::Spec", error.message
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

  # An included file that is a named pipe blocks usage's read until another
  # process writes it, so the read lasts as long as the test wants without a
  # command of ours. A process writes it, not a Ruby thread, which a read
  # holding the GVL would keep from ever running. The writer keeps the pipe
  # open for a second after it writes: on macOS under load, a reader still
  # waking in open(2) when a writer has already written and closed finds no
  # writer and blocks for good (seen on CI, and in 2 of 150 runs of this
  # test beside five others), so the read lasts until the writer closes.
  def test_reading_a_spec_releases_the_gvl_while_a_file_is_read
    skip "named pipes need Unix" unless File.respond_to?(:mkfifo) && !Gem.win_platform?

    Dir.mktmpdir do |dir|
      pipe = File.join(dir, "shared.kdl")
      File.mkfifo(pipe)
      writer = Process.spawn("sh", "-c", %({ echo 'flag "--shared"'; sleep 1; } > "$1"), "sh", pipe)
      ticks = 0
      ticker = Thread.new { loop { ticks += 1; sleep 0.01 } }
      spec = U::Spec.parse_str_with_path(%(bin "ex"\ninclude file="shared.kdl"\n), File.join(dir, "ex.usage.kdl"))
      ticker.kill
      Process.wait(writer)

      assert_equal ["shared"], spec.cmd.flags.map(&:name)
      assert_operator ticks, :>, 5, "another thread ran #{ticks} times during a 1 s read"
    end
  end

  def test_is_true_and_is_false
    assert U::Spec.is_true(true)
    refute U::Spec.is_true(false)
    assert U::Spec.is_false(false)
    refute U::Spec.is_false(true)
  end
end
