# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT
#++

require "ferro/usage"
require "minitest/autorun"

# What the usage tests share.
module UsageSuite
  # The gem's directory.
  ROOT = File.expand_path("..", __dir__)

  # The gem's test fixtures.
  FIXTURES = File.join(ROOT, "test", "fixtures")

  U = Ferro::Usage

  # The spec in +kdl+, which must read.
  private def spec(kdl)
    U::Spec.from_str(kdl)
  end

  # +text+ with the indentation of its least indented line removed, as
  # insta's inline snapshots compare, which the crate's tests use.
  private def dedent(text)
    lines = text.lines
    indent = lines.reject { |line| line.strip.empty? }.map { |line| line[/\A */].size }.min || 0
    lines.map { |line| line.strip.empty? ? "\n" : line[indent..] }.join
  end
end
