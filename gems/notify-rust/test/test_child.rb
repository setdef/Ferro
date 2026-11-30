# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# The child Ruby that in_child starts. Ruby on Windows expands the braces
# of each command-line argument before it runs anything, so a program
# given as <tt>-e</tt> that holds comma-separated braces never starts
# (Ruby v4.0.10 <tt>win32/win32.c:1597-1615</tt>, <tt>dir.c:3194-3250</tt>).
class TestChild < Minitest::Test
  include NotifySuite

  # Twenty-four brace pairs expand into sixteen million patterns.
  def test_a_child_runs_a_script_that_holds_braces
    braces = "{a,b}" * 24

    value, = in_child("'#{braces}'.size")

    assert_equal braces.size, value
  end
end
