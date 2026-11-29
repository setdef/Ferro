# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT
#++

require "ferro/usage/ferro_usage"

module Ferro
  module Usage
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: MIT
    # SPDX-SnippetCopyrightText: 2025 Jeff Dickey
    # SPDX-SnippetComment: Spec and its readers, from usage-lib 7.4.1
    #   src/spec/mod.rs:48-1717
    #++

    # A usage spec: the commands, flags, and arguments of a program, read
    # from the KDL that describes them.
    #
    # A program that describes its command line once, in a spec, can
    # parse its arguments by it (Parser), print its help from it
    # (Docs::Cli.render_help), and have its reference, man page, and
    # completions generated from the same file by the usage CLI. Read one
    # with Spec.from_str or Spec.parse_file; a mistake in it raises an
    # Error::UsageErr, such as Error::UsageErr::KdlError for text that is
    # not KDL.
    #
    # A spec Spec.from_str or another reader answers is the caller's own,
    # as Rust returns an owned value, and changes as Rust code changes one
    # (plan 026, decision 1). Each field has a writer, such as +name=+,
    # which stores a copy of what it is given. Each reader answers a frozen
    # copy of the field, so changing what it answers raises +FrozenError+
    # where it would otherwise change a copy the spec does not hold: copy a
    # nested value with +dup+, as Rust's +Clone+, change the copy, and write
    # it back. A frozen spec is shareable between Ractors, as usage's +Spec+
    # is +Send+ and +Sync+; an unfrozen one reaches another Ractor as a
    # copy. #to_s writes it back as KDL.
    #
    # Rust's module <tt>usage::spec</tt> and this class have one Ruby name,
    # so the class also holds that module's items.
    #
    # Mirrors usage's +Spec+ (<tt>src/spec/mod.rs:48-194</tt>).
    #
    # === Example
    #
    #   spec = Ferro::Usage::Spec.from_str(<<~KDL)
    #     bin "mycli"
    #     flag "-v --verbose"
    #     arg "<file>"
    #   KDL
    #   spec.to_s # => "name mycli\nbin mycli\nflag \"-v --verbose\"\narg <file>\n"
    #
    #   cmd = spec.cmd.dup
    #   cmd.help = "Prints a file"
    #   spec.cmd = cmd
    #   spec.cmd.help # => "Prints a file"
    class Spec
      include Model::Owned
      private_class_method :new, :allocate

      ##
      # :singleton-method: default
      # usage's +Default+ for +Spec+, a value of the caller's own
      # (plan 026, decision 3).

      ##
      # :attr_accessor: name
      # Its Rust field <tt>Spec::name</tt> (<tt>src/spec/mod.rs:51</tt>), a
      # String.

      ##
      # :attr_accessor: bin
      # Its Rust field <tt>Spec::bin</tt> (<tt>src/spec/mod.rs:52</tt>), a
      # String.

      ##
      # :attr_accessor: cmd
      # Its Rust field <tt>Spec::cmd</tt> (<tt>src/spec/mod.rs:53</tt>), a
      # #SpecCommand.

      ##
      # :attr_accessor: version
      # Its Rust field <tt>Spec::version</tt> (<tt>src/spec/mod.rs:56</tt>), a
      # String, or +nil+.

      ##
      # :attr_accessor: long_version
      # Its Rust field <tt>Spec::long_version</tt>
      # (<tt>src/spec/mod.rs:58</tt>), a String, or +nil+.

      ##
      # :attr_accessor: usage
      # Its Rust field <tt>Spec::usage</tt> (<tt>src/spec/mod.rs:59</tt>), a
      # String.

      ##
      # :attr_accessor: complete
      # Its Rust field <tt>Spec::complete</tt> (<tt>src/spec/mod.rs:60</tt>),
      # a Hash of String names to #SpecComplete values.

      ##
      # :attr_accessor: views
      # Named executable surfaces promoted from commands in this canonical
      # spec. Its Rust field <tt>Spec::views</tt>
      # (<tt>src/spec/mod.rs:63</tt>), a Hash of String names to #SpecView
      # values.

      ##
      # :attr_accessor: flagsets
      # Reusable flag declarations, by name. Its Rust field
      # <tt>Spec::flagsets</tt> (<tt>src/spec/mod.rs:70</tt>), a Hash of
      # String names to #SpecFlagSet values.

      ##
      # :attr_accessor: sources
      # Every file this spec was read from: its own path, each +include+, and
      # external output schema files, recursively. Its Rust field
      # <tt>Spec::sources</tt> (<tt>src/spec/mod.rs:80</tt>), an Array of
      # Strings, paths.

      ##
      # :attr_accessor: source_code_link_template
      # Its Rust field <tt>Spec::source_code_link_template</tt>
      # (<tt>src/spec/mod.rs:83</tt>), a String, or +nil+.

      ##
      # :attr_accessor: repository
      # Where the CLI's source lives, e.g. Its Rust field
      # <tt>Spec::repository</tt> (<tt>src/spec/mod.rs:91</tt>), a String, or
      # +nil+.

      ##
      # :attr_accessor: author
      # Its Rust field <tt>Spec::author</tt> (<tt>src/spec/mod.rs:93</tt>), a
      # String, or +nil+.

      ##
      # :attr_accessor: about
      # Its Rust field <tt>Spec::about</tt> (<tt>src/spec/mod.rs:95</tt>), a
      # String, or +nil+.

      ##
      # :attr_accessor: about_long
      # Its Rust field <tt>Spec::about_long</tt>
      # (<tt>src/spec/mod.rs:97</tt>), a String, or +nil+.

      ##
      # :attr_accessor: about_md
      # Its Rust field <tt>Spec::about_md</tt> (<tt>src/spec/mod.rs:99</tt>),
      # a String, or +nil+.

      ##
      # :attr_accessor: license
      # Its Rust field <tt>Spec::license</tt> (<tt>src/spec/mod.rs:101</tt>),
      # a String, or +nil+.

      ##
      # :attr_accessor: logo
      # Art printed on the program's own help page, as the author wrote it.
      # Its Rust field <tt>Spec::logo</tt> (<tt>src/spec/mod.rs:111</tt>), a
      # String, or +nil+.

      ##
      # :attr_accessor: logo_style
      # How +Self::logo+ is coloured, from the +help_template+ style
      # vocabulary. Its Rust field <tt>Spec::logo_style</tt>
      # (<tt>src/spec/mod.rs:118</tt>), a String, or +nil+.

      ##
      # :attr_accessor: before_help
      # Its Rust field <tt>Spec::before_help</tt>
      # (<tt>src/spec/mod.rs:120</tt>), a String, or +nil+.

      ##
      # :attr_accessor: after_help
      # Its Rust field <tt>Spec::after_help</tt>
      # (<tt>src/spec/mod.rs:122</tt>), a String, or +nil+.

      ##
      # :attr_accessor: before_help_long
      # Its Rust field <tt>Spec::before_help_long</tt>
      # (<tt>src/spec/mod.rs:124</tt>), a String, or +nil+.

      ##
      # :attr_accessor: after_help_long
      # Its Rust field <tt>Spec::after_help_long</tt>
      # (<tt>src/spec/mod.rs:126</tt>), a String, or +nil+.

      ##
      # :attr_accessor: help_template
      # How every page in this CLI is laid out, as named sections. Its Rust
      # field <tt>Spec::help_template</tt> (<tt>src/spec/mod.rs:137</tt>), a
      # String, or +nil+.

      ##
      # :attr_accessor: disable_help
      # Its Rust field <tt>Spec::disable_help</tt>
      # (<tt>src/spec/mod.rs:139</tt>), +true+ or +false+, or +nil+.

      ##
      # :attr_accessor: min_usage_version
      # Its Rust field <tt>Spec::min_usage_version</tt>
      # (<tt>src/spec/mod.rs:141</tt>), a String, or +nil+.

      ##
      # :attr_accessor: examples
      # Its Rust field <tt>Spec::examples</tt> (<tt>src/spec/mod.rs:143</tt>),
      # an Array of #Spec::Cmd::SpecExample values.

      ##
      # :attr_accessor: outputs
      # CLI-wide outputs, inherited by every command that does not say
      # otherwise. Its Rust field <tt>Spec::outputs</tt>
      # (<tt>src/spec/mod.rs:146</tt>), an Array of #SpecOutput values.

      ##
      # :attr_accessor: select
      # The CLI-wide flag whose value picks among +Self::outputs+. Its Rust
      # field <tt>Spec::select</tt> (<tt>src/spec/mod.rs:149</tt>), a String,
      # or +nil+.

      ##
      # :attr_accessor: exit_codes
      # CLI-wide exit codes, refined per command rather than replaced. Its
      # Rust field <tt>Spec::exit_codes</tt> (<tt>src/spec/mod.rs:152</tt>),
      # an Array of #SpecExitCode values.

      ##
      # :attr_accessor: default_subcommand
      # Default subcommand to use when first non-flag argument is not a known
      # subcommand. Its Rust field <tt>Spec::default_subcommand</tt>
      # (<tt>src/spec/mod.rs:156</tt>), a String, or +nil+.

      ##
      # :attr_accessor: default_subcommand_flags
      # Opt in to routing flags of the default command before its first
      # positional. Its Rust field <tt>Spec::default_subcommand_flags</tt>
      # (<tt>src/spec/mod.rs:159</tt>), +true+ or +false+.

      ##
      # :attr_accessor: default_subcommand_flags_set
      # Its Rust field <tt>Spec::default_subcommand_flags_set</tt>
      # (<tt>src/spec/mod.rs:161</tt>), +true+ or +false+.

      ##
      # :attr_accessor: default_subcommand_on_empty
      # Opt in to selecting the default subcommand for empty successful input.
      # Its Rust field <tt>Spec::default_subcommand_on_empty</tt>
      # (<tt>src/spec/mod.rs:164</tt>), +true+ or +false+.

      ##
      # :attr_accessor: default_subcommand_on_empty_set
      # Its Rust field <tt>Spec::default_subcommand_on_empty_set</tt>
      # (<tt>src/spec/mod.rs:166</tt>), +true+ or +false+.

      ##
      # :attr_accessor: default_subcommand_help
      # Opt in to appending the default command's help page after the root
      # page. Its Rust field <tt>Spec::default_subcommand_help</tt>
      # (<tt>src/spec/mod.rs:169</tt>), +true+ or +false+.

      ##
      # :attr_accessor: default_subcommand_help_set
      # Its Rust field <tt>Spec::default_subcommand_help_set</tt>
      # (<tt>src/spec/mod.rs:171</tt>), +true+ or +false+.

      ##
      # :attr_accessor: multicall
      # Whether argv0's basename selects a subcommand (busybox-style applets).
      # Its Rust field <tt>Spec::multicall</tt>
      # (<tt>src/spec/mod.rs:179</tt>), +true+ or +false+.

      ##
      # :attr_accessor: unknown_flags
      # What to do with a flag-like token that names no declared flag, for the
      # whole CLI. Its Rust field <tt>Spec::unknown_flags</tt>
      # (<tt>src/spec/mod.rs:189</tt>), an #UnknownFlags, or +nil+.

      ##
      # :attr_accessor: config
      # The config the program reads besides its command line. Its Rust
      # field <tt>Spec::config</tt> (<tt>src/spec/mod.rs:54</tt>), a
      # Spec::Config::SpecConfig.

      ##
      # :attr_accessor: unknown_env
      # Refuse environment variables under a prefix that nothing in the spec
      # declares. Its Rust field <tt>Spec::unknown_env</tt>
      # (<tt>src/spec/mod.rs:193</tt>), a #SpecUnknownEnv, or +nil+.

      ##
      # :method: debug
      # usage's derived +Debug+ text for the spec, formatted by Rust.
      # +inspect+ stays Ruby's.

      ##
      # :method: is_empty
      # Whether the spec declares nothing: no name, bin, usage, commands,
      # config, completions, views, or examples. Mirrors
      # <tt>Spec::is_empty</tt> (<tt>src/spec/mod.rs:376-385</tt>).

      # The completion for +arg+ of +cmd+: the argument's own, or the one
      # the spec or the command declares for its name, or +nil+. Mirrors
      # <tt>Spec::completer</tt> (<tt>src/spec/mod.rs:397-409</tt>).
      #
      # [cmd] SpecCommand.
      # [arg] SpecArg.
      def completer(cmd, arg)
        Native.spec_completer(self, cmd, arg)
      end

      # The spec of the view +id+ names, as a program of its own. Raises
      # Error::UsageErr::InvalidView when the spec declares no such view.
      # Mirrors <tt>Spec::for_view</tt> (<tt>src/spec/mod.rs:416-589</tt>).
      #
      # [id] String.
      def for_view(id)
        Arguments.settle(Native.spec_for_view(self, Arguments.string(id)))
      end

      # The id of the view a program named +program+ runs as, or +nil+ for
      # the spec's own program. Mirrors <tt>Spec::view_for_program</tt>
      # (<tt>src/spec/mod.rs:590-604</tt>).
      #
      # [program] String, such as <tt>$PROGRAM_NAME</tt>.
      def view_for_program(program)
        Native.spec_view_for_program(self, Arguments.string(program))
      end

      ##
      # :method: restamp
      # Recomputes what each command's place in the tree decides (its
      # path, its usage line, and the subcommand lookup) after a command is
      # added by hand, so the spec reads as one that declared the same
      # commands in KDL. Changes the spec and answers +nil+; a frozen spec
      # raises +FrozenError+. Mirrors <tt>Spec::restamp</tt>
      # (<tt>src/spec/mod.rs:197-211</tt>).

      ##
      # :method: merge
      # :call-seq: merge(other)
      #
      # Merges +other+ into this spec: each field +other+ sets replaces this
      # spec's, and its commands, flags, and arguments join this spec's.
      # Changes the spec and answers +nil+, as Rust's <tt>&mut self</tt>
      # method does, where Ruby's Hash#merge answers a new value; +other+
      # stays as it was. Mirrors <tt>Spec::merge</tt>
      # (<tt>src/spec/mod.rs:1036-1100</tt>).

      # Resolves every +mount+ from +outputs+, a Hash of each mount's +run+
      # text to the spec its command would print, without running anything,
      # then restamps the spec. A mount +outputs+ lacks raises
      # Error::UsageErr::MissingMountOutput, leaving the spec as usage
      # leaves it. Answers +nil+; a frozen spec raises +FrozenError+.
      # Mirrors <tt>Spec::resolve_mount_outputs</tt>
      # (<tt>src/spec/mod.rs:213-261</tt>).
      #
      # [outputs] Hash of String to String.
      def resolve_mount_outputs(outputs)
        Arguments.settle(Native.spec_resolve_mount_outputs(self, Arguments.env(outputs)))
      end

      # A spec of +cmd+ alone: its name as the spec's +name+ and +bin+, its
      # help as the spec's +about+, restamped. Mirrors
      # <tt>impl From<SpecCommand> for Spec</tt>
      # (<tt>src/spec/mod.rs:1687-1707</tt>).
      #
      # [cmd] SpecCommand.
      def self.from(cmd)
        Native.spec_from_command(cmd)
      end

      # Reads a spec from KDL +text+, as Spec.from_str does. usage marks it
      # <tt>#[deprecated]</tt> with no note, so each call warns in the
      # +:deprecated+ category, which Ruby prints only when
      # <tt>Warning[:deprecated]</tt> is on. Mirrors
      # <tt>Spec::parse_spec</tt> (<tt>src/spec/mod.rs:371-374</tt>).
      #
      # [text] String.
      def self.parse_spec(text)
        warn("Ferro::Usage::Spec.parse_spec is deprecated, as usage's Spec::parse_spec is", category: :deprecated, uplevel: 1)
        Arguments.settle(Native.spec_parse_spec(Arguments.string(text)))
      end

      # Reads a spec from KDL +text+. Mirrors <tt>impl FromStr for
      # Spec</tt> (<tt>src/spec/mod.rs:1645-1656</tt>): Rust's
      # <tt>text.parse::<Spec>()</tt>.
      #
      # Raises Error::UsageErr for text that is not a spec.
      #
      # [text] String.
      #
      # === Example
      #
      #   Ferro::Usage::Spec.from_str(%(bin "mycli")).to_s # => "name mycli\nbin mycli\n"
      def self.from_str(text)
        Arguments.settle(Native.spec_from_str(Arguments.string(text)))
      end

      # Reads the spec in the file at +path+, with the files it includes,
      # and runs the command of each +mount+ it declares. A spec with no
      # +bin+ takes the file's name. Mirrors <tt>Spec::parse_file</tt>
      # (<tt>src/spec/mod.rs:262-307</tt>).
      #
      # Raises Error::UsageErr::FileError for a file that cannot be read,
      # and the other Error::UsageErr classes for one that is not a spec.
      #
      # [path] String, or an object that answers +to_path+.
      def self.parse_file(path)
        Arguments.settle(Native.spec_parse_file(Arguments.path(path)))
      end

      # Reads the spec a script carries in its comments
      # (<tt># USAGE ...</tt> lines), at +path+. Mirrors
      # <tt>Spec::parse_script</tt> (<tt>src/spec/mod.rs:309-324</tt>).
      #
      # [path] String, or an object that answers +to_path+.
      def self.parse_script(path)
        Arguments.settle(Native.spec_parse_script(Arguments.path(path)))
      end

      # Reads the spec a script's text carries in its comments. Mirrors
      # <tt>Spec::parse_script_str</tt> (<tt>src/spec/mod.rs:333-335</tt>).
      #
      # [text] String.
      def self.parse_script_str(text)
        Arguments.settle(Native.spec_parse_script_str(Arguments.string(text)))
      end

      # Reads a spec from +text+ as if from the file at +path+, which names
      # it in diagnostics and is where its includes are found. Mirrors
      # <tt>Spec::parse_str_with_path</tt> (<tt>src/spec/mod.rs:345-347</tt>).
      #
      # [text] String.
      # [path] String, or an object that answers +to_path+.
      def self.parse_str_with_path(text, path)
        Arguments.settle(Native.spec_parse_str_with_path(Arguments.string(text), Arguments.path(path)))
      end

      # As Spec.parse_str_with_path, reading +env+ in place of the process
      # environment where an include names a variable. Mirrors
      # <tt>Spec::parse_str_with_path_and_env</tt>
      # (<tt>src/spec/mod.rs:356-364</tt>).
      #
      # [text] String.
      # [path] String, or an object that answers +to_path+.
      # [env] Hash of String to String.
      def self.parse_str_with_path_and_env(text, path, env)
        Arguments.settle(
          Native.spec_parse_str_with_path_and_env(Arguments.string(text), Arguments.path(path), Arguments.env(env)),
        )
      end

      # Whether +value+ is +true+. Mirrors <tt>usage::spec::is_true</tt>
      # (<tt>src/spec/mod.rs:1709-1712</tt>), which the crate's serializer
      # uses.
      #
      # [value] +true+ or +false+.
      def self.is_true(value)
        Native.spec_is_true(value)
      end

      # Whether +value+ is +false+. Mirrors <tt>usage::spec::is_false</tt>
      # (<tt>src/spec/mod.rs:1714-1717</tt>).
      #
      # [value] +true+ or +false+.
      def self.is_false(value)
        Native.spec_is_false(value)
      end

      # The spec as KDL, which Spec.from_str reads back. Mirrors
      # <tt>impl Display for Spec</tt> (<tt>src/spec/mod.rs:1281-1643</tt>).
      def to_s
        Native.spec_to_s(self)
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
