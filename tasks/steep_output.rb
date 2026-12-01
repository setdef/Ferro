# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

require "open3"

# Runs Steep and fails when it logs an error, as when it crashes while
# checking a file.
#
# Steep reports a crash inside its code as a log line at the
# <tt>FATAL</tt> level, skips that file, and carries on to print "No type
# error detected" and exit zero, so the gate passed with the file unchecked
# (Steep 2.1.0 did so on <tt>super() { ... }</tt> in a subclass whose
# +initialize+ takes an argument). It logs a comparison it cannot decide, and
# the lines of a crash's backtrace, at the <tt>ERROR</tt> level, with the
# same exit. This runner reads the output instead of trusting the exit
# status.
class SteepOutput
  # The line Steep's logger writes at its +FATAL+ or +ERROR+ level: a
  # timestamp, the level, and the Steep version in brackets, which a type
  # error's diagnostic never starts with. The progress dots Steep prints
  # before it can come first on the line.
  LOGGED = /\A[.FE]*\d{4}-\d\d-\d\d \d\d:\d\d:\d\d\.\d+: (?:FATAL|ERROR): \[Steep /

  # Raised when Steep fails or logs an error; the message lists the lines.
  class Failure < StandardError; end

  # The +FATAL+ and +ERROR+ lines in +output+, each cut before its position
  # path, which repeats the whole stack of nodes Steep was in.
  def self.errors(output)
    output.lines.grep(LOGGED).map { |line| line.chomp.sub(/\A[^\]]*\]( \[[^\]]*\])*/, "").strip }
  end

  # Runs +command+, echoing its output to +out+, and raises Failure if it
  # exits non-zero or logs an error. Returns the output.
  def self.run!(*command, out: $stdout)
    out.puts command.join(" ")
    output, status = Open3.capture2e(*command)
    out.print output
    raise Failure, "#{command.join(' ')} failed" unless status.success?

    found = errors(output)
    raise Failure, "#{command.join(' ')} logged an error:\n#{found.map { |line| "  #{line}" }.join("\n")}" if found.any?

    output
  end
end
