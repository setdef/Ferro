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
    # SPDX-SnippetComment: SpecGroup, usage-lib 7.4.1 src/spec/group.rs:29-160
    #++

    # A group of flags and arguments, of which one, or several when
    # +multiple+, must be given when +required+. Mirrors usage's +SpecGroup+
    # (<tt>src/spec/group.rs:29-45</tt>).
    class SpecGroup
      include Model::Owned
      private_class_method :allocate

      ##
      # :singleton-method: default
      # usage's +Default+ for +SpecGroup+, a value of the caller's own
      # (plan 026, decision 3).

      ##
      # :singleton-method: new
      # :call-seq: new(name, members)
      #
      # usage's <tt>SpecGroup::new</tt> (<tt>src/spec/group.rs:50-60</tt>), a value
      # of the caller's own (plan 026, decision 3).

      ##
      # :attr_accessor: name
      # What this group is called. Its Rust field <tt>SpecGroup::name</tt>
      # (<tt>src/spec/group.rs:34</tt>), a String.

      ##
      # :attr_accessor: members
      # The arguments in the group, as selectors. Its Rust field
      # <tt>SpecGroup::members</tt> (<tt>src/spec/group.rs:38</tt>), an Array
      # of Strings.

      ##
      # :attr_accessor: required
      # Whether at least one member has to be given. Its Rust field
      # <tt>SpecGroup::required</tt> (<tt>src/spec/group.rs:41</tt>), +true+
      # or +false+.

      ##
      # :attr_accessor: multiple
      # Whether more than one member may be given. Its Rust field
      # <tt>SpecGroup::multiple</tt> (<tt>src/spec/group.rs:44</tt>), +true+
      # or +false+.

      ##
      # :method: debug
      # usage's derived +Debug+ text, formatted by Rust. +inspect+ stays
      # Ruby's.

      ##
      # :method: usage
      # The group's usage text. Mirrors <tt>SpecGroup::usage</tt>
      # (<tt>src/spec/group.rs:129-150</tt>).

      ##
      # :method: to_s
      # The group as a spec writes it. Mirrors <tt>impl Display for
      # SpecGroup</tt> (<tt>src/spec/group.rs:151-160</tt>).
    end

    class Spec
      # Rust's module <tt>usage::spec::group</tt>.
      module Group
        # The same class as Ferro::Usage::SpecGroup.
        SpecGroup = Usage::SpecGroup
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
