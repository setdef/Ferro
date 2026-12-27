# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"

# Deep nesting in every call that recurses over a spec or a parse result, on
# the main thread and on another Ruby thread, in a child Ruby with a time
# limit: an overflow on a Ruby thread's 1 MiB stack hangs the process where
# the call releases the GVL and raises SystemStackError where it holds it,
# and ends it on the main thread of Windows.
class TestStack < Minitest::Test
  include UsageSuite

  LIMIT = 25

  # Runs +script+ in a child Ruby with the gem loaded, and answers its
  # exit status, its standard output, and its standard error. A child still
  # running after +limit+ seconds is killed and the test fails, whatever the
  # child had printed: a status is no judge of a child that was killed, on
  # Windows least of all, where a kill reports exit status 0.
  private def probe(script, limit: LIMIT)
    child = %(require "ferro/usage_lib"\n#{script})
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
      messages = err.value
      flunk "the child Ruby ran past #{limit} s and was killed: #{messages.lines.first(2).join.strip[0, 160]}; #{printed.lines.grep(/ seconds: /).map(&:strip).join(', ')}" if timed_out

      [thread.value.to_s, printed, messages]
    end
  end

  # Each line of the child's output is "name: ok" or "name: " and the
  # error it raised. A call the child never reached has no line.
  private def assert_all_finish(script, names, limit: LIMIT)
    status, out, err = probe(script, limit:)
    lines = out.lines.grep(/: /).to_h { |line| line.chomp.split(": ", 2) }
    failed = names.reject { |name| lines[name] == "ok" }.map { |name| "#{name} (#{lines.fetch(name, 'no line')})" }

    seconds = out.lines.grep(/ seconds: /).map(&:strip).join(", ")

    assert_empty failed, "#{status}; err=#{err.lines.first(2).join.strip[0, 160]}; #{seconds}"
  end

  def test_a_child_that_prints_every_line_and_then_hangs_fails
    failure = assert_raises(Minitest::Assertion) do
      assert_all_finish(%($stdout.sync = true\nputs "call: ok"\nat_exit { sleep }), %w[call], limit: 1)
    end

    assert_includes failure.message, "ran past 1 s and was killed"
  end

  PRELUDE = <<~RUBY
    U = Ferro::UsageLib
    $stdout.sync = true
    def deep(d) = U::Spec.from_str(%(bin "a"\\n) + (%(cmd "c" {\\n) * d) + ("}\\n" * d))
    def words(d) = ["a"] + (["c"] * d)
    def attempt(name)
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      yield
      puts "\#{name}: ok"
    rescue Exception => e # rubocop:disable Lint/RescueException
      puts "\#{name}: \#{e.class} \#{e.message.lines.first.to_s.strip[0, 80]}"
    ensure
      puts "\#{name} seconds: \#{(Process.clock_gettime(Process::CLOCK_MONOTONIC) - started).round(3)}"
    end
    def run(where, depth, names)
      spec = deep(depth)
      words = words(depth)
      copy = spec.dup
      cmd = spec.cmd
      calls = CALLS.slice(*names)
      work = -> { calls.each { |name, call| attempt(name) { call.call(spec, words, copy, cmd) } } }
      where == "main" ? work.call : Thread.new(&work).value
    end
  RUBY

  # Each call over a deep spec, as a lambda of the spec, the words that
  # walk it, a copy, and its root command.
  CALLS_RUBY = <<~RUBY
    CO = U::Complete::CompleteOptions
    CALLS = {
      "parse" => ->(s, w, *) { $parsed = U::Parser.new(s).parse(w) },
      "explain" => ->(s, w, *) { U::Parser.new(s).explain(w) },
      "parse_partial" => ->(s, w, *) { U::Parse.parse_partial(s, w) },
      "parse_output_cmd" => ->(*) { $parsed.cmd },
      "parse_output_debug" => ->(*) { $parsed.debug },
      "to_s" => ->(s, *) { s.to_s },
      "debug" => ->(s, *) { s.debug },
      "dup" => ->(s, *) { s.dup },
      "clone" => ->(s, *) { s.clone },
      "write_after_dup" => ->(s, w, copy, *) { copy.dup.tap { |c| c.name = "x" } },
      "cmd" => ->(s, *) { s.cmd },
      "cmd_debug" => ->(s, w, c, cmd) { cmd.debug },
      "subcommands" => ->(s, w, c, cmd) { cmd.subcommands },
      "find_subcommand" => ->(s, w, c, cmd) { cmd.find_subcommand("c") },
      "all_subcommands" => ->(s, w, c, cmd) { cmd.all_subcommands },
      "max_effect" => ->(s, w, c, cmd) { cmd.max_effect },
      "command_usage" => ->(s, w, c, cmd) { U::SpecCommand.usage(cmd) },
      "write_cmd" => ->(s, w, c, cmd) { s.dup.tap { |d| d.cmd = cmd } },
      "from_command" => ->(s, w, c, cmd) { U::Spec.from(cmd) },
      "restamp" => ->(s, *) { s.dup.restamp },
      "merge" => ->(s, w, copy, *) { s.dup.merge(copy) },
      "merge_into_a_shallow_spec" => ->(s, *) { U::Spec.default.merge(s) },
      "view_for_program" => ->(s, *) { s.view_for_program("a") },
      "effective_outputs" => ->(s, w, c, cmd) { U.effective_outputs(s, [cmd]) },
      "markdown" => ->(s, *) { U::Docs::Markdown::MarkdownRenderer.new(s).render_spec },
      "markdown_cmd" => ->(s, w, c, cmd) { U::Docs::Markdown::MarkdownRenderer.new(U::Spec.default).render_cmd(cmd) },
      "markdown_dup" => ->(s, *) { U::Docs::Markdown::MarkdownRenderer.new(s).dup },
      "markdown_debug" => ->(s, *) { U::Docs::Markdown::MarkdownRenderer.new(s).debug },
      "markdown_with" => ->(s, *) { U::Docs::Markdown::MarkdownRenderer.new(s).with_header_level(2) },
      "manpage" => ->(s, *) { U::Docs::Manpage::ManpageRenderer.new(s).render },
      "manpage_dup" => ->(s, *) { U::Docs::Manpage::ManpageRenderer.new(s).dup },
      "manpage_debug" => ->(s, *) { U::Docs::Manpage::ManpageRenderer.new(s).debug },
      "help" => ->(s, w, c, cmd) { U::Docs::Cli.render_help(s, cmd, true) },
      "help_styled" => ->(s, w, c, cmd) { U::Docs::Cli.render_help_styled(s, cmd, false, U::Docs::Cli::Style::PLAIN) },
      "runtime_help" => lambda { |s, w, c, cmd|
        U::Docs::Cli.render_runtime_help(s, cmd, false, U::Docs::Cli::Style::PLAIN, nil)
      },
      "complete" => lambda { |s, *|
        U::Complete.complete(CO.new(usage_bin: "usage", shell: "bash", bin: "a", cache_key: nil, spec: s,
          usage_cmd: nil, source_file: nil))
      },
      "sdk_python" => ->(s, *) { U::Sdk::Python.generate(s, U::Sdk::SdkOptions.new(U::Sdk::SdkLanguage::Python, "p", nil)) },
      "sdk_typescript" => lambda { |s, *|
        U::Sdk::Typescript.generate(s, U::Sdk::SdkOptions.new(U::Sdk::SdkLanguage::TypeScript, "p", nil))
      },
      "go" => ->(s, *) { U::Go.generate(s, U::Go::GoOptions.new(package: "p")) },
    }.freeze
  RUBY

  # The calls that exist only in a build with an optional part of usage-lib
  # (Ferro::UsageLib::FEATURES), by the part.
  NEEDS = {
    "markdown" => %w[markdown markdown_cmd markdown_dup markdown_debug markdown_with],
    "manpage" => %w[manpage manpage_dup manpage_debug],
    "cli-help" => %w[help help_styled runtime_help],
  }.freeze

  # The name of each call this build has.
  CALL_NAMES = (CALLS_RUBY.scan(/^ {2}"(\w+)" =>/).flatten -
    NEEDS.except(*U::FEATURES).values.flatten).freeze

  # The calls that take longer than the depth does, since they copy a
  # subtree for each level or walk it for each word.
  QUADRATIC = (%w[parse explain parse_partial parse_output_cmd parse_output_debug all_subcommands markdown go] &
    CALL_NAMES).freeze

  # A depth at which each other call failed before the gem gave them a
  # stack of their own: on a Ruby thread's 1 MiB stack, `debug` and the
  # SDK generators reached 670 levels and the rest fewer, down to 80 for
  # reading a spec.
  DEPTH = 700

  # The outputs of a parse, which `run` reads from the parse it just made.
  PARSE_OUTPUTS = %w[parse_output_cmd parse_output_debug].freeze

  # The quadratic calls, each in a child of its own (a parse with its
  # outputs), so the time limit is for one call: a slow machine stretches
  # a call, and the limit is there to end a hang.
  QUADRATIC_GROUPS = (QUADRATIC - PARSE_OUTPUTS).map { |name| (name == "parse") ? [name, *PARSE_OUTPUTS] : [name] }.freeze

  # A depth at which each of those failed before: they reached 240 levels,
  # `Go.generate` the most with 246. Their time grows with the cube of the
  # depth (0.7 seconds for a parse at 250 levels, 1.2 at 300), so this is
  # this depth is just past the deepest one that failed.
  QUADRATIC_DEPTH = 260

  %w[main other].each do |where|
    define_method(:"test_stack_reading_#{DEPTH}_#{where}") do
      body = (where == "main") ? "attempt('from_str') { deep(#{DEPTH}) }" : "Thread.new { attempt('from_str') { deep(#{DEPTH}) } }.value"
      assert_all_finish("#{PRELUDE}\n#{body}", %w[from_str])
    end

    define_method(:"test_stack_every_call_over_#{DEPTH}_levels_#{where}") do
      names = CALL_NAMES - QUADRATIC
      assert_all_finish("#{PRELUDE}\n#{CALLS_RUBY}\nrun(#{where.inspect}, #{DEPTH}, #{names.inspect})", names)
    end

    QUADRATIC_GROUPS.each do |names|
      define_method(:"test_stack_quadratic_#{names.first}_over_#{QUADRATIC_DEPTH}_levels_#{where}") do
        script = "#{PRELUDE}\n#{CALLS_RUBY}\nrun(#{where.inspect}, #{QUADRATIC_DEPTH}, #{names.inspect})"
        assert_all_finish(script, names)
      end
    end
  end

  # Frees a deep spec, a copy that shares it, a command read from it, and
  # renderers that hold it, on the thread that runs the garbage collector:
  # usage-lib's `Drop` recurses once for each level, on a stack of 1 MiB
  # or less. A renderer over a deep spec drops on a thread of its own, so the
  # child waits for it.
  DROP_RUBY = <<~RUBY
    require "weakref"
    def made(depth) = Thread.new { build(depth) }.value
    def build(depth)
      spec = deep(depth)
      objects = [spec, spec.dup, spec.cmd]
      objects << U::Docs::Markdown::MarkdownRenderer.new(spec) if U::FEATURES.include?("markdown")
      objects << U::Docs::Manpage::ManpageRenderer.new(spec) if U::FEATURES.include?("manpage")
      objects.map { |object| WeakRef.new(object) }
    end
    def churn(depth) = depth.zero? ? 0 : churn(depth - 1) + 1
    def free(depth)
      refs = made(depth)
      churn(200)
      20.times do
        GC.start
        break unless refs.any?(&:weakref_alive?)
      end
      raise "not freed: \#{refs.each_index.select { |i| refs[i].weakref_alive? }}" if refs.any?(&:weakref_alive?)

      sleep 1
    end
  RUBY

  # A spec this deep has about 1.1 million names in its commands' `full_cmd`s
  # and takes a few hundred megabytes with its copies, so it stays well short of
  # the 9,000 to 13,000 levels at which freeing one overflowed a stack of
  # 1 MiB. The Rust tests of `Held`, `ROutput`, and the renderers free
  # commands 100,000 levels deep, which have no `full_cmd`s.
  DROP_DEPTH = 1500

  %w[main other].each do |where|
    define_method(:"test_stack_freeing_a_spec_#{DROP_DEPTH}_levels_deep_#{where}") do
      body = (where == "main") ? "attempt('free') { free(#{DROP_DEPTH}) }" : "Thread.new { attempt('free') { free(#{DROP_DEPTH}) } }.value"
      assert_all_finish("#{PRELUDE}\n#{DROP_RUBY}\n#{body}", %w[free])
    end
  end

  # How shallow a spec has to be for a Ruby thread's stack to hold it.
  [1, 10, 30, 60].each do |depth|
    define_method(:"test_stack_from_str_#{depth}_other") do
      assert_all_finish("#{PRELUDE}\nThread.new { attempt('from_str') { deep(#{depth}) } }.value", %w[from_str])
    end
  end
end
