# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# dirs keeps no state, and the extension keeps no Ruby value in a static,
# so the extension is marked Ractor-safe. Without rb_ext_ractor_safe,
# every call from a non-main Ractor raises Ractor::UnsafeError.
#
# On Windows the script runs in a child process, because of the Ruby 4.0
# barrier bug that docs/contributors/design/translation.md describes ("Ruby
# 4.0's Ractor barrier on Windows"). Elsewhere it runs in this process.
class TestRactor < Minitest::Test
  include DirsSuite

  private def run_script(script)
    return in_child(script) if Gem.win_platform?

    experimental = Warning[:experimental]
    Warning[:experimental] = false
    # A fresh binding each time, so one script's locals are not another's
    # outer variables, which a Ractor's block may not touch.
    JSON.parse(JSON.generate(eval(script, Object.new.instance_eval { binding })))
  ensure
    Warning[:experimental] = experimental unless Gem.win_platform?
  end

  def test_another_ractor_calls_every_function
    result = run_script(<<~RUBY)
      names = #{FUNCTIONS.inspect}
      [Ractor.new(names) { |list| list.map { |name| Ferro::Dirs.public_send(name) } }.value,
        names.map { |name| Ferro::Dirs.public_send(name) }]
    RUBY

    assert_equal result[1], result[0]
    refute_nil result[0][0]
  end
end
