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
    # SPDX-SnippetComment: SpecUnknownEnv, usage-lib 7.4.1 src/spec/unknown_env.rs:35-210
    #++

    # The environment variable prefix a spec owns, as +unknown_env+ declares
    # it: a variable under it that nothing declares or +allow+ lists is a
    # mistake. Mirrors usage's +SpecUnknownEnv+
    # (<tt>src/spec/unknown_env.rs:35-42</tt>).
    class SpecUnknownEnv
      include Model::Owned
      private_class_method :allocate

      ##
      # :singleton-method: default
      # usage's +Default+ for +SpecUnknownEnv+, a value of the caller's own
      # (plan 026, decision 3).

      ##
      # :singleton-method: new
      # :call-seq: new(prefix)
      #
      # usage's <tt>SpecUnknownEnv::new</tt> (<tt>src/spec/unknown_env.rs:45-50</tt>), a value
      # of the caller's own (plan 026, decision 3).

      ##
      # :attr_accessor: prefix
      # Only variables whose names start with this are checked. Its Rust field
      # <tt>SpecUnknownEnv::prefix</tt> (<tt>src/spec/unknown_env.rs:39</tt>),
      # a String.

      ##
      # :attr_writer: allow
      # Variables under the prefix that the spec does not declare but
      # something still reads. Its Rust field <tt>SpecUnknownEnv::allow</tt>
      # (<tt>src/spec/unknown_env.rs:41</tt>), an Array of Strings.

      ##
      # :method: allow
      # :call-seq:
      #   allow -> value
      #   allow(allow) -> self
      #
      # With no argument, the field +allow+, as the writer above has it.
      # With one, usage's builder method <tt>SpecUnknownEnv::allow</tt>
      # (<tt>src/spec/unknown_env.rs:53-56</tt>), which sets the field and answers
      # this object, changed. Rust tells the two apart by syntax; Ruby has
      # one name for both, so the number of arguments does (plan 026,
      # decision 5).

      ##
      # :method: debug
      # usage's derived +Debug+ text, formatted by Rust. +inspect+ stays
      # Ruby's.

      ##
      # :method: ==
      # Whether +other+ has the same prefix and allowed names, as usage's
      # derived +PartialEq+ compares.

      # The variables among +names+ under the prefix that +spec+ neither
      # declares nor allows, sorted. Mirrors <tt>SpecUnknownEnv::unknown</tt>
      # (<tt>src/spec/unknown_env.rs:100-112</tt>).
      #
      # [spec] Spec.
      # [names] Array of Strings, such as <tt>ENV.keys</tt>.
      def unknown(spec, names)
        Native.unknown_env_unknown(self, spec, Arguments.strings(names))
      end
    end

    class Spec
      # Rust's module <tt>usage::spec::unknown_env</tt>.
      module UnknownEnv
        # The same class as Ferro::Usage::SpecUnknownEnv.
        SpecUnknownEnv = Usage::SpecUnknownEnv

        # Every environment variable +spec+ reads, sorted: each flag's and
        # argument's +env+, +env_fallback+, and +deprecated_env+, across every
        # command, clauses included. Mirrors
        # <tt>usage::spec::unknown_env::declared_env_names</tt>
        # (<tt>src/spec/unknown_env.rs:195-210</tt>).
        #
        # [spec] Spec.
        def self.declared_env_names(spec)
          Native.declared_env_names(spec)
        end
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
