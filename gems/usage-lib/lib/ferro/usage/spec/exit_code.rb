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
    # SPDX-SnippetComment: SpecExitCode and effective_exit_codes, usage-lib 7.4.1 src/spec/exit_code.rs:29-115
    #++

    # An exit status a command documents, and what it means, as +exit_code+
    # declares it. Mirrors usage's +SpecExitCode+
    # (<tt>src/spec/exit_code.rs:29-34</tt>).
    class SpecExitCode
      include Model::Owned
      private_class_method :allocate

      ##
      # :singleton-method: default
      # usage's +Default+ for +SpecExitCode+, a value of the caller's own
      # (plan 026, decision 3).

      ##
      # :singleton-method: new
      # :call-seq: new(code, help)
      #
      # usage's <tt>SpecExitCode::new</tt> (<tt>src/spec/exit_code.rs:37-42</tt>), a value
      # of the caller's own (plan 026, decision 3).

      ##
      # :attr_accessor: code
      # Its Rust field <tt>SpecExitCode::code</tt>
      # (<tt>src/spec/exit_code.rs:32</tt>), an Integer.

      ##
      # :attr_accessor: help
      # Its Rust field <tt>SpecExitCode::help</tt>
      # (<tt>src/spec/exit_code.rs:33</tt>), a String.

      ##
      # :method: debug
      # usage's derived +Debug+ text, formatted by Rust. +inspect+ stays
      # Ruby's.
    end

    # The exit codes in force for the command +path+ ends at, under +spec+:
    # the spec's, each replaced by a code of the same number the path's
    # commands declare, nearest last. Mirrors
    # <tt>usage::effective_exit_codes</tt> (<tt>src/spec/exit_code.rs:89-115</tt>);
    # Rust's <tt>effective_exit_codes_ref</tt> takes the same path by
    # reference, which Ruby has no other way to give.
    #
    # [spec] Spec.
    # [path] Array of SpecCommand, from below the root.
    def self.effective_exit_codes(spec, path)
      Native.effective(:exit_codes, spec, Array(path))
    end

    class Spec
      # Rust's module <tt>usage::spec::exit_code</tt>.
      module ExitCode
        # The same class as Ferro::Usage::SpecExitCode.
        SpecExitCode = Usage::SpecExitCode

        # The same as Ferro::Usage.effective_exit_codes.
        def self.effective_exit_codes(spec, path)
          Usage.effective_exit_codes(spec, path)
        end

        # The same as Ferro::Usage.effective_exit_codes, as Rust's
        # <tt>effective_exit_codes_ref</tt>.
        def self.effective_exit_codes_ref(spec, path)
          Usage.effective_exit_codes(spec, path)
        end
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
