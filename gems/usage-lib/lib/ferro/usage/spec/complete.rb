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
      include Model::Frozen

      ##
      # :attr_reader: name
      # Its Rust field <tt>SpecComplete::name</tt>
      # (<tt>src/spec/complete.rs:12</tt>), a String.

      ##
      # :attr_reader: run
      # Its Rust field <tt>SpecComplete::run</tt>
      # (<tt>src/spec/complete.rs:14</tt>), a String, or +nil+.

      ##
      # :attr_reader: descriptions
      # Its Rust field <tt>SpecComplete::descriptions</tt>
      # (<tt>src/spec/complete.rs:16</tt>), +true+ or +false+.

      ##
      # :attr_reader: type_
      # Its Rust field <tt>SpecComplete::type_</tt>
      # (<tt>src/spec/complete.rs:18</tt>), a String, or +nil+.

      ##
      # :attr_reader: delegate
      # A command whose own shell completion answers for this argument. Its
      # Rust field <tt>SpecComplete::delegate</tt>
      # (<tt>src/spec/complete.rs:26</tt>), a String, or +nil+.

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
