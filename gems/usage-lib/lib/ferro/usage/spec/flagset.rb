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
    # SPDX-SnippetComment: SpecFlagSet and SpecUse, usage-lib 7.4.1 src/spec/flagset.rs:49-100
    #++

    # Flags a spec declares once, by name, for commands to +use+. Mirrors
    # usage's +SpecFlagSet+ (<tt>src/spec/flagset.rs:49-72</tt>).
    class SpecFlagSet
      include Model::Owned
      private_class_method :new, :allocate

      ##
      # :singleton-method: default
      # usage's +Default+ for +SpecFlagSet+, a value of the caller's own
      # (plan 026, decision 3).

      ##
      # :attr_accessor: name
      # Its Rust field <tt>SpecFlagSet::name</tt>
      # (<tt>src/spec/flagset.rs:52</tt>), a String.

      ##
      # :attr_accessor: flags
      # Flags declared directly in the set. Its Rust field
      # <tt>SpecFlagSet::flags</tt> (<tt>src/spec/flagset.rs:54</tt>), an
      # Array of #SpecFlag values.

      ##
      # :attr_accessor: uses
      # Sets this one composes, so a big set can be assembled from small ones.
      # Its Rust field <tt>SpecFlagSet::uses</tt>
      # (<tt>src/spec/flagset.rs:61</tt>), an Array of #Spec::Flagset::SpecUse
      # values.

      ##
      # :method: debug
      # usage's derived +Debug+ text, formatted by Rust. +inspect+ stays
      # Ruby's.
    end

    class Spec
      # Rust's module <tt>usage::spec::flagset</tt>, which holds SpecUse, as
      # the crate root does not re-export it.
      module Flagset
        # The same class as Ferro::Usage::SpecFlagSet.
        SpecFlagSet = Usage::SpecFlagSet

        # Where a command +use+s flag sets: their names, and its position
        # among the command's flags. Mirrors usage's +SpecUse+
        # (<tt>src/spec/flagset.rs:75-89</tt>).
        class SpecUse
          include Model::Owned
          private_class_method :new, :allocate

          ##
          # :attr_accessor: names
          # The sets named, in the order they were written. Its Rust field
          # <tt>SpecUse::names</tt> (<tt>src/spec/flagset.rs:79</tt>), an
          # Array of Strings.

          ##
          # :attr_accessor: at
          # Where the expansion belongs in the owner's flag list. Its Rust
          # field <tt>SpecUse::at</tt> (<tt>src/spec/flagset.rs:84</tt>), an
          # Integer.

          ##
          # :method: debug
          # usage's derived +Debug+ text, formatted by Rust. +inspect+ stays
          # Ruby's.
        end
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
