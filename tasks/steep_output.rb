# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

require "open3"

# Runs Steep and fails when it crashes while checking a file.
#
# Steep reports a crash inside its code as a log line at the
# <tt>FATAL</tt> level, skips that file, and carries on to print "No type
# error detected" and exit zero, so the gate passed with the file unchecked
# (Steep 2.1.0 did so on <tt>super() { ... }</tt> in a subclass whose
# +initialize+ takes an argument). This runner reads the output instead of
# trusting the exit status.
class SteepOutput
  # The line Steep's logger writes for a crash: a timestamp, +FATAL+, and the
  # Steep version in brackets, which a type error's diagnostic never starts
  # with. The progress dots Steep prints before it can come first on the
  # line.
  CRASH = /\A[.FE]*\d{4}-\d\d-\d\d \d\d:\d\d:\d\d\.\d+: FATAL: \[Steep /

  # Raised when Steep fails or crashes; the message lists the crashes.
  class Failure < StandardError; end

  # The crash lines in +output+, each cut before its position path, which
  # repeats the whole stack of nodes Steep was in.
  def self.crashes(output)
    output.lines.grep(CRASH).map { |line| line.chomp.sub(/\A[^\]]*\]( \[[^\]]*\])*/, "").strip }
  end

  # Runs +command+, echoing its output to +out+, and raises Failure if it
  # exits non-zero or crashes. Returns the output.
  def self.run!(*command, out: $stdout)
    out.puts command.join(" ")
    output, status = Open3.capture2e(*command)
    out.print output
    raise Failure, "#{command.join(' ')} failed" unless status.success?

    found = crashes(output)
    raise Failure, "#{command.join(' ')} crashed:\n#{found.map { |line| "  #{line}" }.join("\n")}" if found.any?

    output
  end
end
