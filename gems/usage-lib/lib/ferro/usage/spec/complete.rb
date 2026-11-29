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
    # SPDX-SnippetComment: SpecComplete, usage-lib 7.4.1 src/spec/complete.rs:9-56
    #++

    # How a shell completes an argument: the command whose output lists the
    # words, or another program to delegate to. Mirrors usage's +SpecComplete+
    # (<tt>src/spec/complete.rs:9-27</tt>). Rust names a field +type_+, since
    # +type+ is a Rust keyword; so does Ruby.
    class SpecComplete
      include Model::Owned
      private_class_method :allocate

      ##
      # :singleton-method: default
      # usage's +Default+ for +SpecComplete+, a value of the caller's own
      # (plan 026, decision 3).

      ##
      # :singleton-method: new
      # :call-seq: new(name)
      #
      # usage's <tt>SpecComplete::new</tt> (<tt>src/spec/complete.rs:31-36</tt>), a value
      # of the caller's own (plan 026, decision 3).

      ##
      # :attr_accessor: name
      # Its Rust field <tt>SpecComplete::name</tt>
      # (<tt>src/spec/complete.rs:12</tt>), a String.

      ##
      # :attr_writer: run
      # Its Rust field <tt>SpecComplete::run</tt>
      # (<tt>src/spec/complete.rs:14</tt>), a String, or +nil+.

      ##
      # :method: run
      # :call-seq:
      #   run -> value
      #   run(run) -> self
      #
      # With no argument, the field +run+, as the writer above has it.
      # With one, usage's builder method <tt>SpecComplete::run</tt>
      # (<tt>src/spec/complete.rs:39-42</tt>), which sets the field and answers
      # this object, changed. Rust tells the two apart by syntax; Ruby has
      # one name for both, so the number of arguments does (plan 026,
      # decision 5).

      ##
      # :attr_writer: descriptions
      # Its Rust field <tt>SpecComplete::descriptions</tt>
      # (<tt>src/spec/complete.rs:16</tt>), +true+ or +false+.

      ##
      # :method: descriptions
      # :call-seq:
      #   descriptions -> value
      #   descriptions(descriptions) -> self
      #
      # With no argument, the field +descriptions+, as the writer above has it.
      # With one, usage's builder method <tt>SpecComplete::descriptions</tt>
      # (<tt>src/spec/complete.rs:51-54</tt>), which sets the field and answers
      # this object, changed. Rust tells the two apart by syntax; Ruby has
      # one name for both, so the number of arguments does (plan 026,
      # decision 5).

      ##
      # :attr_accessor: type_
      # Its Rust field <tt>SpecComplete::type_</tt>
      # (<tt>src/spec/complete.rs:18</tt>), a String, or +nil+.

      ##
      # :attr_writer: delegate
      # A command whose own shell completion answers for this argument. Its
      # Rust field <tt>SpecComplete::delegate</tt>
      # (<tt>src/spec/complete.rs:26</tt>), a String, or +nil+.

      ##
      # :method: delegate
      # :call-seq:
      #   delegate -> value
      #   delegate(delegate) -> self
      #
      # With no argument, the field +delegate+, as the writer above has it.
      # With one, usage's builder method <tt>SpecComplete::delegate</tt>
      # (<tt>src/spec/complete.rs:45-48</tt>), which sets the field and answers
      # this object, changed. Rust tells the two apart by syntax; Ruby has
      # one name for both, so the number of arguments does (plan 026,
      # decision 5).

      ##
      # :method: debug
      # usage's derived +Debug+ text, formatted by Rust. +inspect+ stays
      # Ruby's.
    end

    class Spec
      # Rust's module <tt>usage::spec::complete</tt>.
      module Complete
        # The same class as Ferro::Usage::SpecComplete.
        SpecComplete = Usage::SpecComplete
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
