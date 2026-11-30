# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

require "test_helper"

# CONTRIBUTING.md, "Security", says never to call Marshal.load or
# YAML.unsafe_load on data from outside the process: loading an object
# runs code the sender chose. A child Ruby that a test starts answers in
# JSON, which loads no object. This test finds each such call in the Ruby
# the repository tracks and refuses the ones that read bytes from
# elsewhere. It can tell one kind apart: a copy made in one process,
# <tt>Marshal.load(Marshal.dump(value))</tt>, reads nothing from outside
# and stays. A call it cannot tell is refused.
#
# Left out are a vendored crate's own files (a gem's vendor/), which the
# repository does not write, comment lines, and this file, which holds the
# calls it seeds as fixtures.
class TestNoUnsafeLoad < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)
  SELF = "test/tasks/test_no_unsafe_load.rb"

  # A load that makes objects from bytes: Marshal's, and YAML's or Psych's
  # unsafe one.
  LOAD = /\b(?:Marshal\.(?:load|restore)|(?:YAML|Psych)\.unsafe_load(?:_file)?)\b/

  # The in-process copy, whose bytes this process has just written.
  COPY = /\bMarshal\.(?:load|restore)\(\s*Marshal\.dump\(/

  WHAT_TO_DO = "Never load objects from data another process wrote (CONTRIBUTING.md, \"Security\"): " \
    "have the child write JSON and read it with JSON.parse."

  # The line numbers in +text+ that load objects from bytes not made in
  # this process.
  private def unsafe_loads(text)
    text.each_line.with_index(1).filter_map do |line, number|
      code = line.lstrip
      next if code.start_with?("#")
      next unless code.match?(LOAD)

      number if code.gsub(COPY, "").match?(LOAD)
    end
  end

  def test_the_check_finds_a_load_of_bytes_from_another_process
    assert_equal [2], unsafe_loads("output = child.read\nvalue = Marshal.load(output)\n")
    assert_equal [1], unsafe_loads("Marshal.restore(File.binread(path))\n")
    assert_equal [1], unsafe_loads("YAML.unsafe_load(File.read(path))\n")
    assert_equal [1], unsafe_loads("Psych.unsafe_load_file(path)\n")
    assert_equal [1], unsafe_loads("kind, *rest = Marshal.load(File.binread(result))\n")
  end

  def test_the_check_leaves_an_in_process_copy_alone
    assert_empty unsafe_loads("copy = Marshal.load(Marshal.dump(original))\n")
    assert_empty unsafe_loads("[original.dup, Marshal.restore(Marshal.dump(original))].each { |copy| check(copy) }\n")
  end

  def test_the_check_refuses_a_copy_that_is_followed_by_another_load
    assert_equal [1], unsafe_loads("Marshal.load(Marshal.dump(value)); Marshal.load(bytes)\n")
  end

  def test_a_comment_is_left_alone
    assert_empty unsafe_loads("  # Never call Marshal.load on a child's answer.\n")
  end

  def test_no_tracked_ruby_loads_objects_from_another_process
    files = Dir.chdir(ROOT) { `git ls-files -z -- '*.rb' '*.rake' Rakefile`.split("\0") }
    files = files.grep_v(%r{\Agems/[^/]+/vendor/}) - [SELF]
    refute_empty files
    offenders = files.filter_map do |path|
      full = File.join(ROOT, path)
      next unless File.file?(full)

      lines = unsafe_loads(File.binread(full).force_encoding(Encoding::UTF_8).scrub)
      "#{path}:#{lines.join(',')}" unless lines.empty?
    end

    assert_empty offenders, WHAT_TO_DO
  end
end
