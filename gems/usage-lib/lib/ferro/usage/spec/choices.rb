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
    # SPDX-SnippetComment: SpecChoices, SpecChoice, and SpecChoiceAlias, usage-lib 7.4.1 src/spec/choices.rs:10-270
    #++

    # The values an argument takes, as its +choices+ declare them: a list,
    # details for some, and perhaps a command whose output lists more.
    #
    # Mirrors usage's +SpecChoices+ (<tt>src/spec/choices.rs:10-37</tt>).
    # usage's +env+ field exists only with its +unstable_choices_env+
    # feature, which an installer may choose (FEATURES): with it, the
    # field has a writer and #set_env is defined; without it, +env+ is
    # usage's method, which answers +nil+ (<tt>src/spec/choices.rs:85-103</tt>).
    class SpecChoices
      include Model::Owned
      private_class_method :allocate

      ##
      # :singleton-method: default
      # usage's +Default+ for +SpecChoices+, a value of the caller's own
      # (plan 026, decision 3).

      ##
      # :singleton-method: new
      # :call-seq: new(choices)
      #
      # usage's <tt>SpecChoices::new</tt> (<tt>src/spec/choices.rs:77-82</tt>), a value
      # of the caller's own (plan 026, decision 3).

      ##
      # :attr_accessor: choices
      # Its Rust field <tt>SpecChoices::choices</tt>
      # (<tt>src/spec/choices.rs:13</tt>), an Array of Strings.

      ##
      # :attr_accessor: details
      # Metadata for canonical values that need more than the shorthand string
      # form. Its Rust field <tt>SpecChoices::details</tt>
      # (<tt>src/spec/choices.rs:16</tt>), an Array of #SpecChoice values.

      ##
      # :attr_accessor: ignore_case
      # Match canonical values and aliases without regard to ASCII case. Its
      # Rust field <tt>SpecChoices::ignore_case</tt>
      # (<tt>src/spec/choices.rs:19</tt>), +true+ or +false+.

      ##
      # :attr_accessor: strict
      # Its Rust field <tt>SpecChoices::strict</tt>
      # (<tt>src/spec/choices.rs:25</tt>), +true+ or +false+.

      ##
      # :attr_accessor: run
      # A shell command whose output lists further values, one per line. Its
      # Rust field <tt>SpecChoices::run</tt>
      # (<tt>src/spec/choices.rs:36</tt>), a String, or +nil+.

      ##
      # :method: debug
      # usage's derived +Debug+ text, formatted by Rust. +inspect+ stays
      # Ruby's.

      ##
      # :method: env
      # The environment variable the choices read values from, or +nil+,
      # always +nil+ in a build without +unstable_choices_env+. Mirrors
      # <tt>SpecChoices::env</tt> (<tt>src/spec/choices.rs:85-96</tt>).

      ##
      # :method: env=
      # :call-seq: env=(env)
      #
      # Writes the field +env+, a String or +nil+. Defined only in a build
      # with +unstable_choices_env+ (FEATURES), as Rust compiles the field
      # only then (<tt>src/spec/choices.rs:26-28</tt>).

      ##
      # :method: set_env
      # :call-seq: set_env(env)
      #
      # Sets +env+, a String or +nil+, and answers +nil+. Defined only in a
      # build with +unstable_choices_env+ (FEATURES). Mirrors
      # <tt>SpecChoices::set_env</tt> (<tt>src/spec/choices.rs:98-101</tt>).

      ##
      # :method: values
      # The declared values, as an Array of Strings, without running +run+.
      # Mirrors <tt>SpecChoices::values</tt>
      # (<tt>src/spec/choices.rs:207-209</tt>).

      # Whether +value+ is one of the declared values, without running +run+.
      # Mirrors <tt>SpecChoices::matches</tt> (<tt>src/spec/choices.rs:257-259</tt>).
      #
      # [value] String.
      def matches(value)
        Native.choices_matches(self, Arguments.string(value))
      end

      # Runs the choices' +run+ command, with +env+ added to its environment,
      # and returns the values it printed, one per line, as an Array of
      # Strings; empty when the choices name no command. Raises
      # Error::UsageErr::ShellError when the command fails. Releases the GVL
      # while the command runs. Mirrors <tt>SpecChoices::values_from_run</tt>
      # (<tt>src/spec/choices.rs:217-227</tt>).
      #
      # [env] Hash of String to String, or +nil+.
      def values_from_run(env)
        Arguments.settle(Native.choices_run_values(self, env && Arguments.env(env), false))
      end

      # Every value the choices offer, the declared ones and what +run+ prints,
      # without repeats. Mirrors <tt>SpecChoices::resolved_values</tt>
      # (<tt>src/spec/choices.rs:229-241</tt>).
      #
      # [env] Hash of String to String, or +nil+.
      def resolved_values(env)
        Arguments.settle(Native.choices_run_values(self, env && Arguments.env(env), true))
      end
    end

    # One choice with details: its help, whether it is hidden, and its
    # aliases. Mirrors usage's +SpecChoice+
    # (<tt>src/spec/choices.rs:56-66</tt>).
    class SpecChoice < Data.define(:value, :help, :hide, :aliases)
      # usage's derived +Default+ (<tt>src/spec/choices.rs:57</tt>): an empty
      # value, no help, not hidden, no aliases.
      def self.default
        new("", nil, false, [])
      end

      ##
      # usage's derived +Debug+ text, formatted by Rust.
      def debug
        Native.data_debug("SpecChoice", [value, help, hide, aliases.map { |each| [each.value, each.hide] }])
      end
    end

    # Another word for a choice, and whether help hides it. Mirrors usage's
    # +SpecChoiceAlias+ (<tt>src/spec/choices.rs:67-73</tt>).
    class SpecChoiceAlias < Data.define(:value, :hide)
      # usage's derived +Default+ (<tt>src/spec/choices.rs:68</tt>): an empty
      # value, not hidden.
      def self.default
        new("", false)
      end

      ##
      # usage's derived +Debug+ text, formatted by Rust.
      def debug
        Native.data_debug("SpecChoiceAlias", [value, hide])
      end
    end

    class Spec
      # Rust's module <tt>usage::spec::choices</tt>.
      module Choices
        # The same class as Ferro::Usage::SpecChoices.
        SpecChoices = Usage::SpecChoices

        # The same class as Ferro::Usage::SpecChoice.
        SpecChoice = Usage::SpecChoice

        # The same class as Ferro::Usage::SpecChoiceAlias.
        SpecChoiceAlias = Usage::SpecChoiceAlias
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
