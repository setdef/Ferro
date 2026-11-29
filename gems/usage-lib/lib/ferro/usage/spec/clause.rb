# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT
#++

module Ferro
  module Usage
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: MIT
    # SPDX-SnippetCopyrightText: 2025 Jeff Dickey
    # SPDX-SnippetComment: SpecClause, usage-lib 7.4.1 src/spec/clause.rs:10-115
    #++

    # A repeatable clause of a command: a group of flags and arguments that
    # repeats, each instance ended by its separator. Mirrors usage's
    # +SpecClause+ (<tt>src/spec/clause.rs:10-22</tt>). Rust's +usage+ is a
    # field and a method; Ruby's #usage reads the field (plan 025, decision
    # 19).
    class SpecClause
      include Model::Frozen

      ##
      # :attr_reader: name
      # Its Rust field <tt>SpecClause::name</tt>
      # (<tt>src/spec/clause.rs:13</tt>), a String.

      ##
      # :attr_reader: separator
      # Its Rust field <tt>SpecClause::separator</tt>
      # (<tt>src/spec/clause.rs:14</tt>), a String, or +nil+.

      ##
      # :attr_reader: flags
      # Its Rust field <tt>SpecClause::flags</tt>
      # (<tt>src/spec/clause.rs:15</tt>), an Array of #SpecFlag values.

      ##
      # :attr_reader: args
      # Its Rust field <tt>SpecClause::args</tt>
      # (<tt>src/spec/clause.rs:16</tt>), an Array of #SpecArg values.

      ##
      # :attr_reader: help
      # Its Rust field <tt>SpecClause::help</tt>
      # (<tt>src/spec/clause.rs:18</tt>), a String, or +nil+.

      ##
      # :attr_reader: help_long
      # Its Rust field <tt>SpecClause::help_long</tt>
      # (<tt>src/spec/clause.rs:20</tt>), a String, or +nil+.

      ##
      # :attr_reader: usage
      # Its Rust field <tt>SpecClause::usage</tt>
      # (<tt>src/spec/clause.rs:21</tt>), a String.

      ##
      # :method: debug
      # usage's derived +Debug+ text, formatted by Rust. +inspect+ stays
      # Ruby's.
    end

    class Spec
      # Rust's module <tt>usage::spec::clause</tt>.
      module Clause
        # The same class as Ferro::Usage::SpecClause.
        SpecClause = Usage::SpecClause
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
