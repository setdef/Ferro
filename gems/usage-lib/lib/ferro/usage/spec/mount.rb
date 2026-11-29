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
    # SPDX-SnippetComment: SpecMount, usage-lib 7.4.1 src/spec/mount.rs:10-100
    #++

    # A command whose output is the spec of more commands, mounted at this
    # one. Mirrors usage's +SpecMount+ (<tt>src/spec/mount.rs:10-26</tt>).
    class SpecMount
      include Model::Owned
      private_class_method :allocate

      ##
      # :singleton-method: default
      # usage's +Default+ for +SpecMount+, a value of the caller's own
      # (plan 026, decision 3).

      ##
      # :singleton-method: new
      # :call-seq: new(run)
      #
      # usage's <tt>SpecMount::new</tt> (<tt>src/spec/mount.rs:30-36</tt>), a value
      # of the caller's own (plan 026, decision 3).

      ##
      # :singleton-method: overriding_default
      # :call-seq: overriding_default(run)
      #
      # usage's <tt>SpecMount::overriding_default</tt>
      # (<tt>src/spec/mount.rs:39-45</tt>): a mount whose discovered commands
      # outrank the spec's default subcommand.

      ##
      # :attr_accessor: run
      # Its Rust field <tt>SpecMount::run</tt>
      # (<tt>src/spec/mount.rs:13</tt>), a String.

      ##
      # :attr_accessor: synopsis
      # Display-only arguments for this unresolved mount; never executes
      # discovery. Its Rust field <tt>SpecMount::synopsis</tt>
      # (<tt>src/spec/mount.rs:16</tt>), a String, or +nil+.

      ##
      # :attr_accessor: overrides_default
      # Whether a discovered command may take precedence over
      # +Spec::default_subcommand+(crate::Spec::default_subcommand). Its Rust
      # field <tt>SpecMount::overrides_default</tt>
      # (<tt>src/spec/mount.rs:25</tt>), +true+ or +false+.

      ##
      # :method: debug
      # usage's derived +Debug+ text, formatted by Rust. +inspect+ stays
      # Ruby's.

      ##
      # :method: usage
      # The mount's usage text. Mirrors <tt>SpecMount::usage</tt>
      # (<tt>src/spec/mount.rs:76-94</tt>).

      ##
      # :method: to_s
      # The mount as a spec writes it. Mirrors <tt>impl Display for
      # SpecMount</tt> (<tt>src/spec/mount.rs:95-100</tt>).
    end

    class Spec
      # Rust's module <tt>usage::spec::mount</tt>.
      module Mount
        # The same class as Ferro::Usage::SpecMount.
        SpecMount = Usage::SpecMount
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
