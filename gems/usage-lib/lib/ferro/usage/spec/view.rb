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
    # SPDX-SnippetComment: SpecView, usage-lib 7.4.1 src/spec/view.rs:15-90
    #++

    # A named program a spec carves out of its commands, such as a second
    # binary. Mirrors usage's +SpecView+ (<tt>src/spec/view.rs:15-30</tt>).
    class SpecView
      include Model::Owned
      private_class_method :new, :allocate

      ##
      # :singleton-method: default
      # usage's +Default+ for +SpecView+, a value of the caller's own
      # (plan 026, decision 3).

      ##
      # :attr_accessor: id
      # Stable identifier used to select the view. Its Rust field
      # <tt>SpecView::id</tt> (<tt>src/spec/view.rs:19</tt>), a String.

      ##
      # :attr_accessor: name
      # Program name shown in prose. Its Rust field <tt>SpecView::name</tt>
      # (<tt>src/spec/view.rs:21</tt>), a String.

      ##
      # :attr_accessor: bin
      # Executable name used in usage lines. Its Rust field
      # <tt>SpecView::bin</tt> (<tt>src/spec/view.rs:23</tt>), a String.

      ##
      # :attr_accessor: root
      # Command path promoted to the view's root. Its Rust field
      # <tt>SpecView::root</tt> (<tt>src/spec/view.rs:25</tt>), a String.

      ##
      # :attr_accessor: all_globals
      # Carry every root global into the promoted command. Its Rust field
      # <tt>SpecView::all_globals</tt> (<tt>src/spec/view.rs:27</tt>), +true+
      # or +false+.

      ##
      # :attr_accessor: globals
      # Root-global selectors to carry when +Self::all_globals+ is false. Its
      # Rust field <tt>SpecView::globals</tt> (<tt>src/spec/view.rs:29</tt>),
      # an Array of Strings.

      ##
      # :method: debug
      # usage's derived +Debug+ text, formatted by Rust. +inspect+ stays
      # Ruby's.

      ##
      # :method: to_s
      # The view as a spec writes it. Mirrors <tt>impl Display for
      # SpecView</tt> (<tt>src/spec/view.rs:81-90</tt>).
    end

    class Spec
      # Rust's module <tt>usage::spec::view</tt>.
      module View
        # The same class as Ferro::Usage::SpecView.
        SpecView = Usage::SpecView
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
