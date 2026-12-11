# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"

# Shell completion scripts (usage-lib 7.6.0 src/complete/).
class TestComplete < Minitest::Test
  include UsageSuite

  C = Ferro::UsageLib::Complete

  KITCHEN_SINK = File.read(File.join(UsageSuite::FIXTURES, "kitchen_sink.usage.kdl"))

  private def options(shell, bin: "mycli", cache_key: nil, spec: nil, usage_cmd: nil)
    C::CompleteOptions.new(usage_bin: "usage", shell:, bin:, cache_key:, spec:, usage_cmd:, source_file: nil)
  end

  # SPDX-SnippetBegin
  # SPDX-SnippetCopyrightText: 2025 Jeff Dickey
  # SPDX-License-Identifier: MIT
  # SPDX-SnippetComment: tests of usage-lib 7.6.0's complete, src/complete/mod.rs:92-107,
  #   bash.rs:268-307, fish.rs:165-232, zsh.rs:49 and :271-310, nu.rs:109-140, and
  #   powershell.rs:92-123, whose snapshot files the crate's package leaves out,
  #   so these check what each script must hold

  def test_complete_init_supported_shells
    %w[bash zsh fish].each do |shell|
      refute_empty C.complete_init(shell, "usage"), shell
    end
  end

  def test_complete_init_rejects_unsupported_shell
    error = assert_raises(U::Error::UsageErr::UnsupportedShell) { C.complete_init("nu", "usage") }

    assert_equal ["nu"], error.deconstruct
  end

  def test_each_shell_completes_by_command_with_a_cache_key_or_from_an_embedded_spec
    %w[bash fish zsh nu powershell].each do |shell|
      by_command = C.complete(options(shell, usage_cmd: "mycli complete --usage"))
      cached = C.complete(options(shell, cache_key: "1.2.3", usage_cmd: "mycli complete --usage"))
      embedded = C.complete(options(shell, spec: spec(KITCHEN_SINK)))

      assert_includes by_command, "mycli complete --usage", shell
      refute_equal by_command, cached, shell
      assert_includes embedded, "plugin-1", shell
      refute_equal by_command, embedded, shell
    end
  end

  # A zsh completion script skips inserting the values' longest common prefix
  # when any insert text holds a quote, not only when one starts with a quote.
  def test_zsh_skips_the_common_prefix_when_an_insert_holds_a_quote_anywhere
    menu_test = %([[ "${parts[3]}" == *"'"* ]] && needs_menu=1)
    init = C.complete_init("zsh", "usage")
    by_command = C.complete(options("zsh", usage_cmd: "mycli complete --usage"))
    embedded = C.complete(options("zsh", spec: spec(KITCHEN_SINK)))

    [init, by_command, embedded].each { |script| assert_includes script, menu_test }
    [init, by_command, embedded].each { |script| refute_includes script, %([[ "${parts[3]}" == "'"* ]]) }
  end

  def test_complete_fish_spec_escapes_backslashes
    spec = spec(<<~'KDL')
      bin "ubug"
      arg "<x>"
      complete "x" run=#"echo '{"name":"main"}' | jq -r '"br-\(.name)"'"#
    KDL
    script = C.complete(options("fish", bin: "ubug", spec:))
    start = script.index("set _usage_spec_ubug '") + "set _usage_spec_ubug '".size
    body = script[start..]
    finish = body.index("'\n") || body.size
    unescaped = body[0...finish].gsub("\\'", "'").gsub("\\\\", "\\")

    assert_equal spec.to_s, unescaped
  end

  # SPDX-SnippetEnd

  def test_an_unsupported_shell_is_refused
    error = assert_raises(U::Error::UsageErr::UnsupportedShell) { C.complete(options("tcsh", usage_cmd: "x")) }

    assert_equal "Unsupported shell: tcsh", error.message
  end

  def test_a_spec_with_a_view_for_the_bin_is_completed_as_that_view
    spec = spec(<<~KDL)
      bin "tool"
      cmd "plugin" {
          flag "--loud"
          cmd "install"
      }
      view "plug" root="plugin"
    KDL
    viewed = C.complete(options("bash", bin: "plug", spec:))

    assert_includes viewed, "plug"
    refute_equal C.complete(options("bash", bin: "tool", spec:)), viewed
  end

  def test_options_hold_a_frozen_copy_of_the_spec
    spec = spec(%(bin "ex"\n))
    opts = options("bash", spec:)

    assert_predicate opts.spec, :frozen?
    assert_predicate opts, :frozen?
    assert_nil options("bash").spec
  end

  def test_arguments_are_checked
    assert_raises(TypeError) { C.complete("bash") }
    assert_raises(TypeError) { C.complete(options(7)) }
    assert_raises(TypeError) { C.complete(options("bash", spec: "bin ex")) }
    assert_raises(TypeError) { C.complete_init(nil, "usage") }
  end
end
