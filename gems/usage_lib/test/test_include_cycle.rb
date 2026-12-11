# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"
require "tmpdir"

# A spec file that includes itself, or two that include each other, never ends
# in usage-lib's reader: each include reads the file again, and no stack is
# large enough. The gem refuses a cycle before the read. Each read runs in a
# child Ruby, so a crash fails the test where it would end this process.
class TestIncludeCycle < Minitest::Test
  include UsageSuite

  # Runs +body+ in a child Ruby with the gem loaded; answers its exit
  # status, its standard output, and the first line of its standard error. A
  # child still running after +limit+ seconds is killed and the test fails,
  # whatever the child had printed: a status is no judge of a child that was
  # killed, on Windows least of all, where a kill reports exit status 0.
  private def child_outcome(body, limit: CHILD_LIMIT)
    child = %(require "ferro/usage_lib"\n$stdout.sync = true\n#{body})
    Open3.popen3(UNBUNDLED, RbConfig.ruby, "-I", LIB, "-") do |stdin, stdout, stderr, thread|
      stdin.binmode.write(child)
      stdin.close
      out = Thread.new { stdout.read }
      err = Thread.new { stderr.read }
      timed_out = !thread.join(limit)
      Process.kill(:KILL, thread.pid) if timed_out
      # Both readers end at the end of the child's pipes, which the child's
      # exit or kill closes. popen3 closes the pipes when this block ends,
      # under a reader that has not read to the end, and Ruby reports that
      # reader's IOError, so each is joined on every way out.
      printed = out.value
      first_error = err.value.lines.first.to_s
      flunk "the child Ruby ran past #{limit} s and was killed: #{first_error}" if timed_out

      [thread.value.to_s, printed, first_error]
    end
  end

  # The line for each of +calls+, a Hash of a name to Ruby source, as
  # "name: Class: message" for what it raised or "name: returned"; the
  # child's status and standard error go in the failure message when a
  # call ended the process before its line.
  private def outcomes(calls, limit = CHILD_LIMIT)
    body = calls.map do |name, source|
      <<~RUBY
        begin
          #{source}
          puts "#{name}: returned"
        rescue Exception => e # rubocop:disable Lint/RescueException
          puts "#{name}: \#{e.class}: \#{e.message.lines.first.to_s.chomp}"
        end
      RUBY
    end
    status, out, err = child_outcome(body.join, limit:)
    lines = out.lines.to_h { |line| line.chomp.split(": ", 2) }
    calls.each_key do |name|
      assert lines.key?(name), "#{name} ended the child with #{status}: #{err}"
    end
    lines
  end

  def test_a_child_that_prints_every_line_and_then_hangs_fails
    failure = assert_raises(Minitest::Assertion) { outcomes({ "call" => "at_exit { sleep }" }, 1) }

    assert_includes failure.message, "ran past 1 s and was killed"
  end

  private def write(dir, name, text)
    File.join(dir, name).tap { |path| File.write(path, text) }
  end

  private def assert_refused(lines, names, files)
    names.each do |name|
      klass, message = lines.fetch(name).split(": ", 2)

      assert_equal "ArgumentError", klass, "#{name}: #{lines[name]}"
      files.each { |file| assert_includes message, file, name }
    end
  end

  def test_a_spec_that_includes_itself_is_refused_through_every_entry_point
    Dir.mktmpdir do |dir|
      path = write(dir, "self.usage.kdl", %(bin "a"\ninclude file="./self.usage.kdl"\n))
      text = File.read(path)
      absolute = %(include file=#{path.dump}\n)
      lines = outcomes(
        "parse_file" => "Ferro::UsageLib::Spec.parse_file(#{path.dump})",
        "parse_str_with_path" => "Ferro::UsageLib::Spec.parse_str_with_path(#{text.dump}, #{path.dump})",
        "parse_str_with_path_and_env" =>
          "Ferro::UsageLib::Spec.parse_str_with_path_and_env(#{%(include file="$D/self.usage.kdl"\n).dump}, " \
          "#{path.dump}, { 'D' => #{dir.dump} })",
        "from_str" => "Ferro::UsageLib::Spec.from_str(#{absolute.dump})",
        "parse_spec" => "Warning[:deprecated] = false; Ferro::UsageLib::Spec.parse_spec(#{absolute.dump})",
      )

      assert_refused(lines, lines.keys, ["self.usage.kdl"])
    end
  end

  def test_a_script_that_includes_itself_is_refused
    Dir.mktmpdir do |dir|
      path = write(dir, "tool", %(#!/bin/sh\n#USAGE bin "a"\n#USAGE include file="./tool"\n))
      absolute = %(#USAGE include file=#{path.dump}\n)
      lines = outcomes(
        "parse_script" => "Ferro::UsageLib::Spec.parse_script(#{path.dump})",
        "parse_file" => "Ferro::UsageLib::Spec.parse_file(#{path.dump})",
        "parse_script_str" => "Ferro::UsageLib::Spec.parse_script_str(#{absolute.dump})",
      )

      assert_refused(lines, lines.keys, ["tool"])
    end
  end

  def test_two_specs_that_include_each_other_are_refused_naming_both
    Dir.mktmpdir do |dir|
      a = write(dir, "a.usage.kdl", %(bin "a"\ninclude file="./b.usage.kdl"\n))
      write(dir, "b.usage.kdl", %(include file="./a.usage.kdl"\n))
      lines = outcomes("parse_file" => "Ferro::UsageLib::Spec.parse_file(#{a.dump})")

      assert_refused(lines, ["parse_file"], %w[a.usage.kdl b.usage.kdl])
    end
  end

  def test_the_message_names_the_files_in_the_cycle_and_not_the_path_into_it
    Dir.mktmpdir do |dir|
      a = write(dir, "a.usage.kdl", %(bin "a"\ninclude file="b.usage.kdl"\n))
      write(dir, "b.usage.kdl", %(include file="c.usage.kdl"\n))
      write(dir, "c.usage.kdl", %(include file="d.usage.kdl"\n))
      write(dir, "d.usage.kdl", %(include file="c.usage.kdl"\n))
      lines = outcomes("parse_file" => "Ferro::UsageLib::Spec.parse_file(#{a.dump})")
      _, message = lines.fetch("parse_file").split(": ", 2)

      assert_refused(lines, ["parse_file"], %w[c.usage.kdl d.usage.kdl])
      refute_includes message, "a.usage.kdl"
      refute_includes message, "b.usage.kdl"
      assert_equal 2, message.scan("c.usage.kdl").size, "the cycle closes on the file it began with: #{message}"
    end
  end

  def test_a_spelling_of_a_path_that_differs_is_the_same_file
    Dir.mktmpdir do |dir|
      Dir.mkdir(File.join(dir, "sub"))
      write(dir, "a.usage.kdl", %(bin "a"\ninclude file="sub/../sub/b.usage.kdl"\n))
      write(File.join(dir, "sub"), "b.usage.kdl", %(include file="../a.usage.kdl"\n))
      lines = outcomes("parse_file" => "Ferro::UsageLib::Spec.parse_file(#{File.join(dir, 'a.usage.kdl').dump})")

      assert_refused(lines, ["parse_file"], %w[a.usage.kdl b.usage.kdl])
    end
  end

  def test_a_symlink_to_a_file_in_the_cycle_is_that_file
    Dir.mktmpdir do |dir|
      a = write(dir, "a.usage.kdl", %(bin "a"\ninclude file="./alias.usage.kdl"\n))
      File.symlink(a, File.join(dir, "alias.usage.kdl"))
    rescue NotImplementedError, Errno::EPERM
      skip "this system makes no symlinks"
    else
      lines = outcomes("parse_file" => "Ferro::UsageLib::Spec.parse_file(#{a.dump})")

      assert_refused(lines, ["parse_file"], ["a.usage.kdl"])
    end
  end

  def test_an_include_that_is_not_a_cycle_reads_as_usage_lib_reads_it
    Dir.mktmpdir do |dir|
      write(dir, "d.usage.kdl", %(env "D_HOME" help="Shared"\n))
      write(dir, "b.usage.kdl", %(include file="./d.usage.kdl"\n))
      write(dir, "c.usage.kdl", %(include file="./d.usage.kdl"\n))
      a = write(dir, "a.usage.kdl", %(bin "a"\ninclude file="./b.usage.kdl"\ninclude file="./c.usage.kdl"\ninclude file="./d.usage.kdl"\n))

      spec = U::Spec.parse_file(a)

      assert_equal "a", spec.bin
      assert_equal ["D_HOME"], spec.cmd.envs.map(&:name).uniq
    end
  end

  def test_a_long_chain_of_includes_is_not_a_cycle
    Dir.mktmpdir do |dir|
      200.times do |index|
        text = (index == 199) ? %(env "LAST"\n) : %(include file="./#{index + 1}.usage.kdl"\n)
        write(dir, "#{index}.usage.kdl", text)
      end

      assert_equal ["LAST"], U::Spec.parse_file(File.join(dir, "0.usage.kdl")).cmd.envs.map(&:name)
    end
  end

  def test_a_failure_the_walk_meets_first_is_the_one_usage_lib_raises
    Dir.mktmpdir do |dir|
      loop = write(dir, "loop.usage.kdl", %(include file="./loop.usage.kdl"\n))
      missing = write(dir, "missing_first.usage.kdl", %(include file="./gone.usage.kdl"\ninclude file="./loop.usage.kdl"\n))
      broken = write(dir, "broken.usage.kdl", %(bin "a"\ninclude file="./invalid.usage.kdl"\ninclude file="./loop.usage.kdl"\n))
      write(dir, "invalid.usage.kdl", %(bin "a\n))
      lines = outcomes(
        "missing" => "Ferro::UsageLib::Spec.parse_file(#{missing.dump})",
        "invalid" => "Ferro::UsageLib::Spec.parse_file(#{broken.dump})",
        "loop" => "Ferro::UsageLib::Spec.parse_file(#{loop.dump})",
      )

      assert_match(/\AFerro::UsageLib::Error::UsageErr::FileError\b/, lines.fetch("missing"))
      assert_match(/\AFerro::UsageLib::Error::UsageErr::KdlError\b/, lines.fetch("invalid"))
      assert_match(/\AArgumentError\b/, lines.fetch("loop"))
    end
  end

  def test_an_include_below_the_top_level_is_not_followed
    Dir.mktmpdir do |dir|
      path = write(dir, "nested.usage.kdl", %(bin "a"\ncmd "c" {\n  include file="./nested.usage.kdl"\n}\n))
      lines = outcomes("parse_file" => "Ferro::UsageLib::Spec.parse_file(#{path.dump})")

      refute_match(/\AArgumentError/, lines.fetch("parse_file"))
    end
  end

  def test_a_relative_include_of_a_string_has_nothing_to_be_relative_to
    error = assert_raises(U::Error::UsageErr::InvalidInput) { U::Spec.from_str(%(include file="./x.usage.kdl"\n)) }

    assert_includes error.debug, "relative includes require a source file"
  end
end
