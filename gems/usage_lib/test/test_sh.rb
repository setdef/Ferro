# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"
require "fileutils"
require "tmpdir"

# Running a run= script (usage-lib 7.6.0 src/sh.rs).
class TestSh < Minitest::Test
  include UsageSuite

  S = Ferro::UsageLib::Sh

  # SPDX-SnippetBegin
  # SPDX-SnippetCopyrightText: 2025 Jeff Dickey
  # SPDX-License-Identifier: MIT
  # SPDX-SnippetComment: tests of usage-lib 7.6.0's sh, src/sh.rs:216-269

  def test_sh_reports_non_utf8_output_instead_of_panicking
    error = assert_raises(U::Error::UsageErr::ShellError) { S.sh(ruby("STDOUT.binmode.write(255.chr)")) }

    assert_includes error.message, "not valid UTF-8"
  end

  def test_sh_returns_stdout
    assert_includes S.sh("echo hello"), "hello"
  end

  def test_sh_fails_on_a_nonzero_exit
    error = assert_raises(U::Error::UsageErr::ShellError) { S.sh("exit 1") }

    assert_includes error.message, "exited with code 1"
  end

  def test_sh_with_env_adds_to_the_inherited_environment
    env = { "USAGE_TEST_SH_WITH_ENV" => "from the map" }
    script = ruby(%(print ENV.fetch("USAGE_TEST_SH_WITH_ENV"), (" with path" if ENV.key?("PATH"))))

    assert_equal "from the map with path", S.sh_with_env(script, env)
  end

  def test_sh_exposes_the_usage_version
    assert_equal "7.6.0", S.sh(ruby(%(print ENV.fetch("__USAGE"))))
  end

  # SPDX-SnippetEnd

  def test_sh_with_env_with_nil_is_sh
    assert_includes S.sh_with_env("echo hello", nil), "hello"
  end

  def test_arguments_are_checked
    assert_raises(TypeError) { S.sh(7) }
    assert_raises(TypeError) { S.sh_with_env("echo", { "A" => 1 }) }
    assert_raises(TypeError) { S.sh_with_env("echo", "A=1") }
  end

  # A script may run as long as it likes, so both entry points run it
  # without the GVL (UsageSuite#releases_during).
  def test_other_threads_run_while_the_script_does
    assert_includes assert_released("sh") { S.sh("echo hello") }, "hello"
    assert_includes assert_released("sh_with_env") { S.sh_with_env("echo hello", { "A" => "1" }) }, "hello"
  end

  # A script that runs this Ruby on a file holding +code+. usage runs a
  # script with sh -c, and on Windows with cmd /c where it finds no sh
  # (src/sh.rs:33); the crate's tests of output bytes and the environment
  # are written for sh alone (#[cfg(unix)]). A program, its switches, and a
  # file name, none holding a space or a quote, read alike in both shells,
  # so each test runs on every system, whichever shell usage finds. The
  # child needs no gem, and without the switches it loads the Bundler that
  # the test process's RUBYOPT names.
  private def ruby(code)
    @dir = Dir.mktmpdir("ferro-usage-sh")
    file = File.join(@dir, "script.rb")
    File.write(file, code)
    words = [RbConfig.ruby, "--disable-gems", "--disable-rubyopt", file]
    script = words.join(" ")
    flunk "#{script.inspect} holds a path with a space or a quote, which one of the shells would split" if words.grep(/[ "']/).any?

    script
  end

  def teardown
    FileUtils.remove_entry(@dir) if @dir
  end
end
