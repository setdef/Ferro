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
    # field and a method; Ruby's #usage reads the field, and SpecClause.usage
    # is the method.
    class SpecClause
      include Model::Owned
      private_class_method :new, :allocate

      ##
      # :singleton-method: default
      # usage's +Default+ for +SpecClause+, a value of the caller's own
      # (plan 026, decision 3).

      ##
      # :attr_accessor: name
      # Its Rust field <tt>SpecClause::name</tt>
      # (<tt>src/spec/clause.rs:13</tt>), a String.

      ##
      # :attr_accessor: separator
      # Its Rust field <tt>SpecClause::separator</tt>
      # (<tt>src/spec/clause.rs:14</tt>), a String, or +nil+.

      ##
      # :attr_accessor: flags
      # Its Rust field <tt>SpecClause::flags</tt>
      # (<tt>src/spec/clause.rs:15</tt>), an Array of #SpecFlag values.

      ##
      # :attr_accessor: args
      # Its Rust field <tt>SpecClause::args</tt>
      # (<tt>src/spec/clause.rs:16</tt>), an Array of #SpecArg values.

      ##
      # :attr_accessor: help
      # Its Rust field <tt>SpecClause::help</tt>
      # (<tt>src/spec/clause.rs:18</tt>), a String, or +nil+.

      ##
      # :attr_accessor: help_long
      # Its Rust field <tt>SpecClause::help_long</tt>
      # (<tt>src/spec/clause.rs:20</tt>), a String, or +nil+.

      ##
      # :attr_accessor: usage
      # Generated usage string, as usage stored it. Its Rust field
      # <tt>SpecClause::usage</tt> (<tt>src/spec/clause.rs:21</tt>), a String.
      # SpecClause.usage computes the string from the clause as it is.

      ##
      # :singleton-method: usage
      # call-seq: usage(clause) -> String
      #
      # The usage string of +clause+, computed from its other fields as
      # usage's <tt>SpecClause::usage</tt> does (<tt>src/spec/clause.rs:108-127</tt>). The
      # instance method #usage reads the field of the same name, which holds
      # what usage stored when it read the value and does not follow a later
      # change through a writer; this answers for the value as it is now.
      #
      # It is a class method that takes the clause, because Ruby cannot hold
      # a field reader and a method of one name that both take no argument,
      # and the field keeps the name. Rust's fully qualified call
      # <tt>SpecClause::usage(&clause)</tt> is the call
      # <tt>SpecClause.usage(clause)</tt>.
      #
      # [clause] SpecClause.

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
