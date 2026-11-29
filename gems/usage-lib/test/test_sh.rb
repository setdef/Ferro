# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"

# Running a run= script (usage-lib 7.4.1 src/sh.rs).
class TestSh < Minitest::Test
  include UsageSuite

  S = Ferro::Usage::Sh

  # SPDX-SnippetBegin
  # SPDX-SnippetCopyrightText: 2025 Jeff Dickey
  # SPDX-License-Identifier: MIT
  # SPDX-SnippetComment: tests of usage-lib 7.4.1's sh, src/sh.rs:216-269

  def test_sh_reports_non_utf8_output_instead_of_panicking
    posix_only
    error = assert_raises(U::Error::UsageErr::ShellError) { S.sh("printf '\\377'") }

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
    posix_only
    env = { "USAGE_TEST_SH_WITH_ENV" => "from the map" }

    assert_equal "from the map with path",
      S.sh_with_env("echo \"$USAGE_TEST_SH_WITH_ENV${PATH:+ with path}\"", env).strip
  end

  def test_sh_exposes_the_usage_version
    posix_only

    assert_equal "7.4.1", S.sh("echo $__USAGE").strip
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

  def test_other_threads_run_while_the_script_does
    ticks = 0
    ticker = Thread.new { loop { ticks += 1; sleep 0.01 } }
    S.sh("sleep 1")
    ticker.kill

    assert_operator ticks, :>, 10
  end

  # The crate runs these tests on Unix alone (#[cfg(unix)]): on Windows
  # without a POSIX sh, usage falls back to cmd /c, which spells them
  # differently.
  private def posix_only
    skip "usage runs this test on Unix only (src/sh.rs, #[cfg(unix)])" if Gem.win_platform?
  end
end
