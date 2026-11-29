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
    # SPDX-SnippetComment: SpecCommand, SpecExample, and SpecHeading, usage-lib 7.4.1 src/spec/cmd.rs:41-1140
    #++

    # A command of a spec: the root, or one of its subcommands, with its
    # flags, arguments, and help.
    #
    # Spec#cmd is the root; SpecCommand#subcommands holds the commands under
    # it, by name, and ParseOutput#cmd is the one a command line chose. A
    # command owns its value, with a reader and a writer for each field. Each
    # reader returns a frozen copy of what usage holds, so a command read from
    # a spec or a parse is frozen and its writers raise +FrozenError+. To
    # change one, copy it with +dup+, change the copy, and write it back.
    # SpecCommand.default answers a command of your own, which is not frozen.
    #
    # Mirrors usage's +SpecCommand+ (<tt>src/spec/cmd.rs:41-249</tt>). Rust's
    # +usage+ is both a field and a method of the command; Ruby's #usage reads
    # the field, which usage writes from the method when it reads a spec, and
    # SpecCommand.usage is the method.
    #
    # === Example
    #
    #  run = spec.cmd.find_subcommand("run")
    #  run.full_cmd          # => ["run"]
    #  run.flags.map(&:name) # => ["script", "os", ...]
    class SpecCommand
      include Model::Owned
      private_class_method :new, :allocate

      ##
      # :singleton-method: default
      # usage's +Default+ for +SpecCommand+, a value of the caller's own.

      ##
      # :attr_accessor: full_cmd
      # Full command path from root (e.g., "git", "remote", "add"). Its Rust
      # field <tt>SpecCommand::full_cmd</tt> (<tt>src/spec/cmd.rs:45</tt>), an
      # Array of Strings.

      ##
      # :attr_accessor: usage
      # Generated usage string, as usage stored it. Its Rust field
      # <tt>SpecCommand::usage</tt> (<tt>src/spec/cmd.rs:47</tt>), a String.
      # SpecCommand.usage computes the string from the command as it is.

      ##
      # :singleton-method: usage
      # call-seq: usage(command) -> String
      #
      # The usage string of +command+, computed from its other fields as
      # usage's <tt>SpecCommand::usage</tt> does (<tt>src/spec/cmd.rs:818-820</tt>,
      # which answers <tt>:826-892</tt>). The instance method #usage reads the field of the same name, which holds
      # what usage stored when it read the value and does not follow a later
      # change through a writer; this answers for the value as it is now.
      #
      # It is a class method that takes the command, because Ruby cannot hold
      # a field reader and a method of one name that both take no argument,
      # and the field keeps the name. Rust's fully qualified call
      # <tt>SpecCommand::usage(&command)</tt> is the call
      # <tt>SpecCommand.usage(command)</tt>.
      #
      # [command] SpecCommand.

      ##
      # :attr_accessor: subcommands
      # Nested subcommands indexed by name. Its Rust field
      # <tt>SpecCommand::subcommands</tt> (<tt>src/spec/cmd.rs:49</tt>), a
      # Hash of String names to #SpecCommand values.

      ##
      # :attr_accessor: args
      # Positional arguments for this command. Its Rust field
      # <tt>SpecCommand::args</tt> (<tt>src/spec/cmd.rs:51</tt>), an Array of
      # #SpecArg values.

      ##
      # :attr_accessor: clause
      # A repeatable separator-delimited positional group. Its Rust field
      # <tt>SpecCommand::clause</tt> (<tt>src/spec/cmd.rs:54</tt>), a
      # #SpecClause, or +nil+.

      ##
      # :attr_accessor: flags
      # Flags/options for this command. Its Rust field
      # <tt>SpecCommand::flags</tt> (<tt>src/spec/cmd.rs:56</tt>), an Array of
      # #SpecFlag values.

      ##
      # :attr_accessor: mounts
      # Mounted external specs. Its Rust field <tt>SpecCommand::mounts</tt>
      # (<tt>src/spec/cmd.rs:66</tt>), an Array of #SpecMount values.

      ##
      # :attr_accessor: groups
      # Sets of flags that relate to one another as a set. Its Rust field
      # <tt>SpecCommand::groups</tt> (<tt>src/spec/cmd.rs:72</tt>), an Array
      # of #SpecGroup values.

      ##
      # :attr_accessor: deprecated
      # Deprecation message if this command is deprecated. Its Rust field
      # <tt>SpecCommand::deprecated</tt> (<tt>src/spec/cmd.rs:75</tt>), a
      # String, or +nil+.

      ##
      # :attr_accessor: deprecated_warn_at
      # Version at which consumers should begin warning about this command.
      # Its Rust field <tt>SpecCommand::deprecated_warn_at</tt>
      # (<tt>src/spec/cmd.rs:78</tt>), a String, or +nil+.

      ##
      # :attr_accessor: deprecated_remove_at
      # Version at which consumers expect this command to be removed. Its Rust
      # field <tt>SpecCommand::deprecated_remove_at</tt>
      # (<tt>src/spec/cmd.rs:81</tt>), a String, or +nil+.

      ##
      # :attr_accessor: effect
      # What running this command does to the world: read, write or
      # destructive. Its Rust field <tt>SpecCommand::effect</tt>
      # (<tt>src/spec/cmd.rs:85</tt>), a #SpecCommandEffect, or +nil+.

      ##
      # :attr_accessor: unknown_flags
      # What to do here with a flag-like token that names no declared flag.
      # Its Rust field <tt>SpecCommand::unknown_flags</tt>
      # (<tt>src/spec/cmd.rs:93</tt>), an #UnknownFlags, or +nil+.

      ##
      # :attr_accessor: hide
      # Whether to hide this command from help output. Its Rust field
      # <tt>SpecCommand::hide</tt> (<tt>src/spec/cmd.rs:95</tt>), +true+ or
      # +false+.

      ##
      # :attr_accessor: help_heading
      # Help section this command appears under in its parent's command list.
      # Its Rust field <tt>SpecCommand::help_heading</tt>
      # (<tt>src/spec/cmd.rs:98</tt>), a String, or +nil+.

      ##
      # :attr_accessor: surface
      # Named audience or contract surface this command belongs to. Its Rust
      # field <tt>SpecCommand::surface</tt> (<tt>src/spec/cmd.rs:101</tt>), a
      # String, or +nil+.

      ##
      # :attr_accessor: available_if
      # Descriptive conditions under which this command is available. Its Rust
      # field <tt>SpecCommand::available_if</tt>
      # (<tt>src/spec/cmd.rs:104</tt>), an Array of Strings.

      ##
      # :attr_accessor: display_order
      # Explicit placement within its parent's command section. Its Rust field
      # <tt>SpecCommand::display_order</tt> (<tt>src/spec/cmd.rs:107</tt>), an
      # Integer, or +nil+.

      ##
      # :attr_accessor: mounted
      # True when this command came from a +SpecMount+, i.e. Its Rust field
      # <tt>SpecCommand::mounted</tt> (<tt>src/spec/cmd.rs:118</tt>), +true+
      # or +false+.

      ##
      # :attr_accessor: flags_from_mount
      # True when a +SpecMount+ brought flags of its own onto this command.
      # Its Rust field <tt>SpecCommand::flags_from_mount</tt>
      # (<tt>src/spec/cmd.rs:126</tt>), +true+ or +false+.

      ##
      # :attr_accessor: subcommand_required
      # Whether a subcommand must be provided. Its Rust field
      # <tt>SpecCommand::subcommand_required</tt>
      # (<tt>src/spec/cmd.rs:129</tt>), +true+ or +false+.

      ##
      # :attr_accessor: subcommand_help_heading
      # Heading used for this command's subcommand section. Its Rust field
      # <tt>SpecCommand::subcommand_help_heading</tt>
      # (<tt>src/spec/cmd.rs:132</tt>), a String, or +nil+.

      ##
      # :attr_accessor: subcommand_value_name
      # Placeholder used for subcommands in the synopsis. Its Rust field
      # <tt>SpecCommand::subcommand_value_name</tt>
      # (<tt>src/spec/cmd.rs:135</tt>), a String, or +nil+.

      ##
      # :attr_accessor: next_line_help
      # Put each argument, flag, and subcommand description on the following
      # line. Its Rust field <tt>SpecCommand::next_line_help</tt>
      # (<tt>src/spec/cmd.rs:138</tt>), +true+ or +false+.

      ##
      # :attr_accessor: flatten_help
      # Expand each visible subcommand's summary and arguments into this
      # command's help page. Its Rust field <tt>SpecCommand::flatten_help</tt>
      # (<tt>src/spec/cmd.rs:141</tt>), +true+ or +false+.

      ##
      # :attr_accessor: term_width
      # Fixed help width. Its Rust field <tt>SpecCommand::term_width</tt>
      # (<tt>src/spec/cmd.rs:144</tt>), an Integer, or +nil+.

      ##
      # :attr_accessor: max_term_width
      # Maximum detected terminal width when +term_width+ is unset. Its Rust
      # field <tt>SpecCommand::max_term_width</tt>
      # (<tt>src/spec/cmd.rs:147</tt>), an Integer, or +nil+.

      ##
      # :attr_accessor: external_subcommand
      # Whether an unmatched word is forwarded as an external command plus the
      # rest of argv. Its Rust field <tt>SpecCommand::external_subcommand</tt>
      # (<tt>src/spec/cmd.rs:155</tt>), +true+ or +false+.

      ##
      # :attr_accessor: arg_required_else_help
      # Whether a bare invocation of this command shows its help. Its Rust
      # field <tt>SpecCommand::arg_required_else_help</tt>
      # (<tt>src/spec/cmd.rs:158</tt>), +true+ or +false+.

      ##
      # :attr_accessor: disable_help_flag
      # Its Rust field <tt>SpecCommand::disable_help_flag</tt>
      # (<tt>src/spec/cmd.rs:160</tt>), +true+ or +false+.

      ##
      # :attr_accessor: disable_help_subcommand
      # Its Rust field <tt>SpecCommand::disable_help_subcommand</tt>
      # (<tt>src/spec/cmd.rs:162</tt>), +true+ or +false+.

      ##
      # :attr_accessor: disable_version_flag
      # Its Rust field <tt>SpecCommand::disable_version_flag</tt>
      # (<tt>src/spec/cmd.rs:164</tt>), +true+ or +false+.

      ##
      # :attr_accessor: dont_delimit_trailing_values
      # Whether delimiter splitting is disabled after +--+ or for an automatic
      # trailing arg. Its Rust field
      # <tt>SpecCommand::dont_delimit_trailing_values</tt>
      # (<tt>src/spec/cmd.rs:167</tt>), +true+ or +false+.

      ##
      # :attr_accessor: args_override_self
      # Whether a later occurrence of a single-valued argument replaces the
      # earlier one. Its Rust field <tt>SpecCommand::args_override_self</tt>
      # (<tt>src/spec/cmd.rs:170</tt>), +true+ or +false+.

      ##
      # :attr_accessor: subcommand_negates_reqs
      # Whether selecting a subcommand satisfies this command's required
      # arguments. Its Rust field
      # <tt>SpecCommand::subcommand_negates_reqs</tt>
      # (<tt>src/spec/cmd.rs:173</tt>), +true+ or +false+.

      ##
      # :attr_accessor: args_conflicts_with_subcommands
      # Whether binding an argument prevents selecting a later subcommand. Its
      # Rust field <tt>SpecCommand::args_conflicts_with_subcommands</tt>
      # (<tt>src/spec/cmd.rs:176</tt>), +true+ or +false+.

      ##
      # :attr_accessor: subcommand_precedence_over_arg
      # Its Rust field <tt>SpecCommand::subcommand_precedence_over_arg</tt>
      # (<tt>src/spec/cmd.rs:178</tt>), +true+ or +false+.

      ##
      # :attr_accessor: allow_missing_positional
      # Allow required positionals after optional positionals to claim the
      # remaining words. Its Rust field
      # <tt>SpecCommand::allow_missing_positional</tt>
      # (<tt>src/spec/cmd.rs:181</tt>), +true+ or +false+.

      ##
      # :attr_accessor: restart_token
      # Token that resets argument parsing, allowing multiple command
      # invocations. Its Rust field <tt>SpecCommand::restart_token</tt>
      # (<tt>src/spec/cmd.rs:185</tt>), a String, or +nil+.

      ##
      # :attr_accessor: help
      # Short help text shown in command listings. Its Rust field
      # <tt>SpecCommand::help</tt> (<tt>src/spec/cmd.rs:188</tt>), a String,
      # or +nil+.

      ##
      # :attr_accessor: help_long
      # Extended help text shown with --help. Its Rust field
      # <tt>SpecCommand::help_long</tt> (<tt>src/spec/cmd.rs:191</tt>), a
      # String, or +nil+.

      ##
      # :attr_accessor: help_md
      # Markdown-formatted help text. Its Rust field
      # <tt>SpecCommand::help_md</tt> (<tt>src/spec/cmd.rs:194</tt>), a
      # String, or +nil+.

      ##
      # :attr_accessor: name
      # Command name (e.g., "install"). Its Rust field
      # <tt>SpecCommand::name</tt> (<tt>src/spec/cmd.rs:196</tt>), a String.

      ##
      # :attr_accessor: aliases
      # Alternative names for this command. Its Rust field
      # <tt>SpecCommand::aliases</tt> (<tt>src/spec/cmd.rs:198</tt>), an Array
      # of Strings.

      ##
      # :attr_accessor: hidden_aliases
      # Hidden alternative names (not shown in help). Its Rust field
      # <tt>SpecCommand::hidden_aliases</tt> (<tt>src/spec/cmd.rs:200</tt>),
      # an Array of Strings.

      ##
      # :attr_accessor: before_help
      # Text displayed before the help content. Its Rust field
      # <tt>SpecCommand::before_help</tt> (<tt>src/spec/cmd.rs:203</tt>), a
      # String, or +nil+.

      ##
      # :attr_accessor: before_help_long
      # Extended text displayed before help content. Its Rust field
      # <tt>SpecCommand::before_help_long</tt> (<tt>src/spec/cmd.rs:206</tt>),
      # a String, or +nil+.

      ##
      # :attr_accessor: before_help_md
      # Markdown text displayed before help content. Its Rust field
      # <tt>SpecCommand::before_help_md</tt> (<tt>src/spec/cmd.rs:209</tt>), a
      # String, or +nil+.

      ##
      # :attr_accessor: after_help
      # Text displayed after the help content. Its Rust field
      # <tt>SpecCommand::after_help</tt> (<tt>src/spec/cmd.rs:212</tt>), a
      # String, or +nil+.

      ##
      # :attr_accessor: after_help_long
      # Extended text displayed after help content. Its Rust field
      # <tt>SpecCommand::after_help_long</tt> (<tt>src/spec/cmd.rs:215</tt>),
      # a String, or +nil+.

      ##
      # :attr_accessor: after_help_md
      # Markdown text displayed after help content. Its Rust field
      # <tt>SpecCommand::after_help_md</tt> (<tt>src/spec/cmd.rs:218</tt>), a
      # String, or +nil+.

      ##
      # :attr_accessor: examples
      # Usage examples for this command. Its Rust field
      # <tt>SpecCommand::examples</tt> (<tt>src/spec/cmd.rs:220</tt>), an
      # Array of #Spec::Cmd::SpecExample values.

      ##
      # :attr_accessor: headings
      # Prose introducing this command's help sections, by heading title. Its
      # Rust field <tt>SpecCommand::headings</tt>
      # (<tt>src/spec/cmd.rs:222</tt>), an Array of #Spec::Cmd::SpecHeading
      # values.

      ##
      # :attr_accessor: outputs
      # What this command writes, and how a consumer should read it. Its Rust
      # field <tt>SpecCommand::outputs</tt> (<tt>src/spec/cmd.rs:228</tt>), an
      # Array of #SpecOutput values.

      ##
      # :attr_accessor: select
      # The flag whose *value* picks among +Self::outputs+, e.g. Its Rust
      # field <tt>SpecCommand::select</tt> (<tt>src/spec/cmd.rs:234</tt>), a
      # String, or +nil+.

      ##
      # :attr_accessor: exit_codes
      # What this command's exit statuses mean. Its Rust field
      # <tt>SpecCommand::exit_codes</tt> (<tt>src/spec/cmd.rs:237</tt>), an
      # Array of #SpecExitCode values.

      ##
      # :attr_accessor: complete
      # Custom completers for arguments. Its Rust field
      # <tt>SpecCommand::complete</tt> (<tt>src/spec/cmd.rs:240</tt>), a Hash
      # of String names to #SpecComplete values.

      ##
      # :method: debug
      # usage's derived +Debug+ text, formatted by Rust. +inspect+ stays
      # Ruby's.

      ##
      # :method: all_subcommands
      # Every command under this one, depth first, as an Array of SpecCommand.
      # Mirrors <tt>SpecCommand::all_subcommands</tt>
      # (<tt>src/spec/cmd.rs:1123-1130</tt>).

      ##
      # :method: max_effect
      # The worst effect any use of the command could have, from its own and
      # every flag's and argument's: a SpecCommandEffect, or +nil+ when none
      # declares one. Mirrors <tt>SpecCommand::max_effect</tt>
      # (<tt>src/spec/effect.rs:99-106</tt>).

      # The subcommand +name+ or an alias of one names, or +nil+. Mirrors
      # <tt>SpecCommand::find_subcommand</tt> (<tt>src/spec/cmd.rs:1132-1160</tt>).
      #
      # [name] String.
      def find_subcommand(name)
        Native.command_find_subcommand(self, Arguments.string(name))
      end

      # The worst effect a use of the command with +flags+ and +args+ could
      # have: a SpecCommandEffect, or +nil+. Mirrors
      # <tt>SpecCommand::effect_of</tt> (<tt>src/spec/effect.rs:72-97</tt>).
      #
      # [flags] Array of SpecFlag.
      # [args] Array of SpecArg.
      def effect_of(flags, args)
        Native.command_effect_of(self, Array(flags), Array(args))
      end
    end

    class Spec
      # Rust's module <tt>usage::spec::cmd</tt>, which holds SpecExample and
      # SpecHeading, as the crate root does not re-export them.
      module Cmd
        # The same class as Ferro::Usage::SpecCommand.
        SpecCommand = Usage::SpecCommand

        # A spec's +example+: a command line, with an optional header and
        # help. Mirrors usage's +SpecExample+
        # (<tt>src/spec/cmd.rs:316-357</tt>).
        class SpecExample
          include Model::Owned
          private_class_method :allocate

          ##
          # :singleton-method: default
          # usage's +Default+ for +SpecExample+, a value of the caller's own.

          ##
          # :singleton-method: new
          # :call-seq: new(code)
          #
          # usage's <tt>SpecExample::new</tt> (<tt>src/spec/cmd.rs:327-332</tt>), a value
          # of the caller's own.

          ##
          # :attr_accessor: code
          # Its Rust field <tt>SpecExample::code</tt>
          # (<tt>src/spec/cmd.rs:319</tt>), a String.

          ##
          # :attr_writer: header
          # Its Rust field <tt>SpecExample::header</tt>
          # (<tt>src/spec/cmd.rs:320</tt>), a String, or +nil+.

          ##
          # :method: header
          # :call-seq:
          #   header -> value
          #   header(header) -> self
          #
          # With no argument, the field +header+, as the writer above has it.
          # With one, usage's builder method <tt>SpecExample::header</tt>
          # (<tt>src/spec/cmd.rs:335-338</tt>), which sets the field and answers
          # this object, changed. Rust tells the two apart by syntax; Ruby has
          # one name for both, so the number of arguments does.

          ##
          # :attr_writer: help
          # Its Rust field <tt>SpecExample::help</tt>
          # (<tt>src/spec/cmd.rs:321</tt>), a String, or +nil+.

          ##
          # :method: help
          # :call-seq:
          #   help -> value
          #   help(help) -> self
          #
          # With no argument, the field +help+, as the writer above has it.
          # With one, usage's builder method <tt>SpecExample::help</tt>
          # (<tt>src/spec/cmd.rs:341-344</tt>), which sets the field and answers
          # this object, changed. Rust tells the two apart by syntax; Ruby has
          # one name for both, so the number of arguments does.

          ##
          # :attr_writer: lang
          # Its Rust field <tt>SpecExample::lang</tt>
          # (<tt>src/spec/cmd.rs:322</tt>), a String.

          ##
          # :method: lang
          # :call-seq:
          #   lang -> value
          #   lang(lang) -> self
          #
          # With no argument, the field +lang+, as the writer above has it.
          # With one, usage's builder method <tt>SpecExample::lang</tt>
          # (<tt>src/spec/cmd.rs:347-350</tt>), which sets the field and answers
          # this object, changed. Rust tells the two apart by syntax; Ruby has
          # one name for both, so the number of arguments does.

          ##
          # :method: debug
          # usage's derived +Debug+ text, formatted by Rust. +inspect+ stays
          # Ruby's.
        end

        # A spec's help heading, with its help. Mirrors usage's +SpecHeading+
        # (<tt>src/spec/cmd.rs:358-372</tt>).
        class SpecHeading
          include Model::Owned
          private_class_method :allocate

          ##
          # :singleton-method: default
          # usage's +Default+ for +SpecHeading+, a value of the caller's own.

          ##
          # :singleton-method: new
          # :call-seq: new(title, help)
          #
          # usage's <tt>SpecHeading::new</tt> (<tt>src/spec/cmd.rs:327-332</tt>), a value
          # of the caller's own.

          ##
          # :attr_accessor: title
          # Its Rust field <tt>SpecHeading::title</tt>
          # (<tt>src/spec/cmd.rs:360</tt>), a String.

          ##
          # :attr_accessor: help
          # Its Rust field <tt>SpecHeading::help</tt>
          # (<tt>src/spec/cmd.rs:361</tt>), a String.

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
