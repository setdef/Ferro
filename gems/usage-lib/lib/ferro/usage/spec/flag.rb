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
    # SPDX-SnippetComment: SpecFlag and its companions, usage-lib 7.4.1 src/spec/flag.rs:23-1660
    #++

    # A flag a command takes, such as <tt>-f --force</tt> or <tt>--os
    # <os></tt>, as a spec declares it with +flag+.
    #
    # Flags compare by name alone, as usage's +PartialEq+ and +Hash+ do
    # (<tt>src/spec/flag.rs:1649-1659</tt>), so a ParseOutput's +flags+, a
    # Hash keyed by flag, finds a flag by any flag of that name. A flag is
    # frozen and has no +new+: read one from a spec, or with
    # SpecFlag.from_str.
    #
    # Mirrors usage's +SpecFlag+ (<tt>src/spec/flag.rs:114-327</tt>).
    #
    # === Example
    #
    #  flag = Ferro::Usage::SpecFlag.from_str("-f --force")
    #  flag.name  # => "force"
    #  flag.short # => ["f"]
    class SpecFlag
      include Model::Owned
      private_class_method :new, :allocate

      ##
      # :singleton-method: default
      # usage's +Default+ for +SpecFlag+, a value of the caller's own
      # (plan 026, decision 3).

      ##
      # :attr_accessor: name
      # Internal name for the flag (derived from long/short if not set). Its
      # Rust field <tt>SpecFlag::name</tt> (<tt>src/spec/flag.rs:118</tt>), a
      # String.

      ##
      # :attr_accessor: usage
      # Generated usage string (e.g., "-v, --verbose"), as usage stored it.
      # Its Rust field <tt>SpecFlag::usage</tt> (<tt>src/spec/flag.rs:120</tt>),
      # a String. SpecFlag.usage computes the string from the flag as it is.

      ##
      # :singleton-method: usage
      # call-seq: usage(flag) -> String
      #
      # The usage string of +flag+, computed from its other fields as
      # usage's <tt>SpecFlag::usage</tt> does (<tt>src/spec/flag.rs:924-958</tt>). The
      # instance method #usage reads the field of the same name, which holds
      # what usage stored when it read the value and does not follow a later
      # change through a writer; this answers for the value as it is now.
      #
      # It is a class method that takes the flag, because Ruby cannot hold
      # a field reader and a method of one name that both take no argument,
      # and the field keeps the name. Rust's fully qualified call
      # <tt>SpecFlag::usage(&flag)</tt> is the call
      # <tt>SpecFlag.usage(flag)</tt>.
      #
      # [flag] SpecFlag.

      ##
      # :attr_accessor: help
      # Short help text shown in command listings. Its Rust field
      # <tt>SpecFlag::help</tt> (<tt>src/spec/flag.rs:123</tt>), a String, or
      # +nil+.

      ##
      # :attr_accessor: help_long
      # Extended help text shown with --help. Its Rust field
      # <tt>SpecFlag::help_long</tt> (<tt>src/spec/flag.rs:126</tt>), a
      # String, or +nil+.

      ##
      # :attr_accessor: help_md
      # Markdown-formatted help text. Its Rust field
      # <tt>SpecFlag::help_md</tt> (<tt>src/spec/flag.rs:129</tt>), a String,
      # or +nil+.

      ##
      # :attr_accessor: admonitions
      # Structured notes and warnings, in presentation order. Its Rust field
      # <tt>SpecFlag::admonitions</tt> (<tt>src/spec/flag.rs:132</tt>), an
      # Array of #SpecAdmonition values.

      ##
      # :attr_accessor: help_first_line
      # First line of help text (auto-generated). Its Rust field
      # <tt>SpecFlag::help_first_line</tt> (<tt>src/spec/flag.rs:135</tt>), a
      # String, or +nil+.

      ##
      # :attr_accessor: short
      # Short flag characters (e.g., 'v' for -v). Its Rust field
      # <tt>SpecFlag::short</tt> (<tt>src/spec/flag.rs:137</tt>), an Array of
      # Strings of one character.

      ##
      # :attr_accessor: hidden_short_aliases
      # Short aliases accepted by parsing but omitted from help and
      # completion. Its Rust field <tt>SpecFlag::hidden_short_aliases</tt>
      # (<tt>src/spec/flag.rs:140</tt>), an Array of Strings of one character.

      ##
      # :attr_accessor: long
      # Long flag names (e.g., "verbose" for --verbose). Its Rust field
      # <tt>SpecFlag::long</tt> (<tt>src/spec/flag.rs:142</tt>), an Array of
      # Strings.

      ##
      # :attr_accessor: hidden_aliases
      # Long aliases accepted by parsing but omitted from help and completion.
      # Its Rust field <tt>SpecFlag::hidden_aliases</tt>
      # (<tt>src/spec/flag.rs:145</tt>), an Array of Strings.

      ##
      # :attr_accessor: required
      # Whether this flag must be provided. Its Rust field
      # <tt>SpecFlag::required</tt> (<tt>src/spec/flag.rs:148</tt>), +true+ or
      # +false+.

      ##
      # :attr_accessor: required_if
      # Flags whose presence makes this flag required. Its Rust field
      # <tt>SpecFlag::required_if</tt> (<tt>src/spec/flag.rs:151</tt>), an
      # Array of Strings.

      ##
      # :attr_accessor: required_if_eq
      # Value conditions, any one of which makes this flag required. Its Rust
      # field <tt>SpecFlag::required_if_eq</tt>
      # (<tt>src/spec/flag.rs:154</tt>), an Array of #SpecRequiredIfEq values.

      ##
      # :attr_accessor: required_if_eq_all
      # Value conditions which must all match to make this flag required. Its
      # Rust field <tt>SpecFlag::required_if_eq_all</tt>
      # (<tt>src/spec/flag.rs:157</tt>), an Array of #SpecRequiredIfEq values.

      ##
      # :attr_accessor: required_unless
      # Flags whose absence makes this flag required. Its Rust field
      # <tt>SpecFlag::required_unless</tt> (<tt>src/spec/flag.rs:160</tt>), an
      # Array of Strings.

      ##
      # :attr_accessor: required_unless_all
      # Only the presence of every selector waives this flag's requirement.
      # Its Rust field <tt>SpecFlag::required_unless_all</tt>
      # (<tt>src/spec/flag.rs:163</tt>), an Array of Strings.

      ##
      # :attr_accessor: deprecated
      # Deprecation message if this flag is deprecated. Its Rust field
      # <tt>SpecFlag::deprecated</tt> (<tt>src/spec/flag.rs:166</tt>), a
      # String, or +nil+.

      ##
      # :attr_accessor: deprecated_warn_at
      # Version at which consumers should begin warning about this flag. Its
      # Rust field <tt>SpecFlag::deprecated_warn_at</tt>
      # (<tt>src/spec/flag.rs:169</tt>), a String, or +nil+.

      ##
      # :attr_accessor: deprecated_remove_at
      # Version at which consumers expect this flag to be removed. Its Rust
      # field <tt>SpecFlag::deprecated_remove_at</tt>
      # (<tt>src/spec/flag.rs:172</tt>), a String, or +nil+.

      ##
      # :attr_accessor: var
      # Whether this flag can be specified multiple times. Its Rust field
      # <tt>SpecFlag::var</tt> (<tt>src/spec/flag.rs:175</tt>), +true+ or
      # +false+.

      ##
      # :attr_accessor: var_min
      # Minimum number of times this flag must appear (for var flags). Its
      # Rust field <tt>SpecFlag::var_min</tt> (<tt>src/spec/flag.rs:178</tt>),
      # an Integer, or +nil+.

      ##
      # :attr_accessor: var_max
      # Maximum number of times this flag can appear (for var flags). Its Rust
      # field <tt>SpecFlag::var_max</tt> (<tt>src/spec/flag.rs:181</tt>), an
      # Integer, or +nil+.

      ##
      # :attr_accessor: hide
      # Whether to hide this flag from help output. Its Rust field
      # <tt>SpecFlag::hide</tt> (<tt>src/spec/flag.rs:183</tt>), +true+ or
      # +false+.

      ##
      # :attr_accessor: hide_default_value
      # Hide the default annotation while keeping the default behavior. Its
      # Rust field <tt>SpecFlag::hide_default_value</tt>
      # (<tt>src/spec/flag.rs:186</tt>), +true+ or +false+.

      ##
      # :attr_accessor: hide_env
      # Hide the environment annotation entirely. Its Rust field
      # <tt>SpecFlag::hide_env</tt> (<tt>src/spec/flag.rs:189</tt>), +true+ or
      # +false+.

      ##
      # :attr_accessor: hide_env_values
      # Hide an environment value while retaining its variable name. Its Rust
      # field <tt>SpecFlag::hide_env_values</tt>
      # (<tt>src/spec/flag.rs:192</tt>), +true+ or +false+.

      ##
      # :attr_accessor: hide_possible_values
      # Hide possible values from help without changing validation. Its Rust
      # field <tt>SpecFlag::hide_possible_values</tt>
      # (<tt>src/spec/flag.rs:195</tt>), +true+ or +false+.

      ##
      # :attr_accessor: hide_short_help
      # Hide this flag only from short help. Its Rust field
      # <tt>SpecFlag::hide_short_help</tt> (<tt>src/spec/flag.rs:198</tt>),
      # +true+ or +false+.

      ##
      # :attr_accessor: hide_long_help
      # Hide this flag only from long help. Its Rust field
      # <tt>SpecFlag::hide_long_help</tt> (<tt>src/spec/flag.rs:201</tt>),
      # +true+ or +false+.

      ##
      # :attr_accessor: global
      # Whether this flag is available to all subcommands. Its Rust field
      # <tt>SpecFlag::global</tt> (<tt>src/spec/flag.rs:203</tt>), +true+ or
      # +false+.

      ##
      # :attr_accessor: count
      # Whether this is a count flag (e.g., -vvv counts as 3). Its Rust field
      # <tt>SpecFlag::count</tt> (<tt>src/spec/flag.rs:206</tt>), +true+ or
      # +false+.

      ##
      # :attr_accessor: arg
      # Argument specification if this flag takes a value. Its Rust field
      # <tt>SpecFlag::arg</tt> (<tt>src/spec/flag.rs:209</tt>), a #SpecArg, or
      # +nil+.

      ##
      # :attr_accessor: default
      # Default value(s) if the flag is not provided. Its Rust field
      # <tt>SpecFlag::default</tt> (<tt>src/spec/flag.rs:212</tt>), an Array
      # of Strings.

      ##
      # :attr_accessor: negate
      # Negation prefix (e.g., "no-" for --no-verbose). Its Rust field
      # <tt>SpecFlag::negate</tt> (<tt>src/spec/flag.rs:215</tt>), a String,
      # or +nil+.

      ##
      # :attr_accessor: overrides
      # Flags that this flag mutually overrides; the last one provided wins.
      # Its Rust field <tt>SpecFlag::overrides</tt>
      # (<tt>src/spec/flag.rs:218</tt>), an Array of Strings.

      ##
      # :attr_accessor: conflicts
      # Flags that cannot be given alongside this one. Its Rust field
      # <tt>SpecFlag::conflicts</tt> (<tt>src/spec/flag.rs:226</tt>), an Array
      # of Strings.

      ##
      # :attr_accessor: requires
      # Flags that must also be given when this one is. Its Rust field
      # <tt>SpecFlag::requires</tt> (<tt>src/spec/flag.rs:240</tt>), an Array
      # of Strings.

      ##
      # :attr_accessor: requires_if
      # Flags required when this flag is explicitly given a particular value.
      # Its Rust field <tt>SpecFlag::requires_if</tt>
      # (<tt>src/spec/flag.rs:246</tt>), an Array of #SpecRequiresIf values.

      ##
      # :attr_accessor: default_if
      # Defaults that apply when another flag is given. Its Rust field
      # <tt>SpecFlag::default_if</tt> (<tt>src/spec/flag.rs:254</tt>), an
      # Array of #SpecDefaultIf values.

      ##
      # :attr_accessor: exclusive
      # Whether this flag must be given on its own. Its Rust field
      # <tt>SpecFlag::exclusive</tt> (<tt>src/spec/flag.rs:262</tt>), +true+
      # or +false+.

      ##
      # :attr_accessor: require_equals
      # Whether the value must be attached with +=+: +--flag=value+ is
      # accepted and +--flag value+ is not. Its Rust field
      # <tt>SpecFlag::require_equals</tt> (<tt>src/spec/flag.rs:267</tt>),
      # +true+ or +false+.

      ##
      # :attr_accessor: value_optional
      # Whether a value-taking flag may be present without a value. Its Rust
      # field <tt>SpecFlag::value_optional</tt>
      # (<tt>src/spec/flag.rs:273</tt>), +true+ or +false+.

      ##
      # :attr_accessor: bool_value
      # Whether a boolean switch accepts an explicit attached value. Its Rust
      # field <tt>SpecFlag::bool_value</tt> (<tt>src/spec/flag.rs:279</tt>),
      # +true+ or +false+.

      ##
      # :attr_accessor: default_missing
      # Value used when the flag is present but no value is given. Its Rust
      # field <tt>SpecFlag::default_missing</tt>
      # (<tt>src/spec/flag.rs:290</tt>), a String, or +nil+.

      ##
      # :attr_accessor: effect
      # Raises the effect of the command when this flag is supplied. Its Rust
      # field <tt>SpecFlag::effect</tt> (<tt>src/spec/flag.rs:294</tt>), a
      # #SpecCommandEffect, or +nil+.

      ##
      # :attr_accessor: env
      # Environment variable that can set this flag's value. Its Rust field
      # <tt>SpecFlag::env</tt> (<tt>src/spec/flag.rs:297</tt>), a String, or
      # +nil+.

      ##
      # :attr_accessor: env_fallback
      # Ordered environment variables consulted after +Self::env+. Its Rust
      # field <tt>SpecFlag::env_fallback</tt> (<tt>src/spec/flag.rs:300</tt>),
      # an Array of Strings.

      ##
      # :attr_accessor: deprecated_env
      # Ordered compatibility aliases consulted last and advertised as
      # deprecated. Its Rust field <tt>SpecFlag::deprecated_env</tt>
      # (<tt>src/spec/flag.rs:303</tt>), an Array of Strings.

      ##
      # :attr_accessor: help_heading
      # Heading this flag is listed under in help output. Its Rust field
      # <tt>SpecFlag::help_heading</tt> (<tt>src/spec/flag.rs:311</tt>), a
      # String, or +nil+.

      ##
      # :attr_accessor: surface
      # Named audience or contract surface this flag belongs to. Its Rust
      # field <tt>SpecFlag::surface</tt> (<tt>src/spec/flag.rs:314</tt>), a
      # String, or +nil+.

      ##
      # :attr_accessor: available_if
      # Descriptive conditions under which this flag is available. Its Rust
      # field <tt>SpecFlag::available_if</tt> (<tt>src/spec/flag.rs:317</tt>),
      # an Array of Strings.

      ##
      # :attr_accessor: display_order
      # Explicit placement within its help section. Its Rust field
      # <tt>SpecFlag::display_order</tt> (<tt>src/spec/flag.rs:320</tt>), an
      # Integer, or +nil+.

      ##
      # :attr_accessor: action
      # Whether this flag binds a value or requests help/version output. Its
      # Rust field <tt>SpecFlag::action</tt> (<tt>src/spec/flag.rs:323</tt>),
      # a #SpecFlagAction.

      ##
      # :attr_accessor: builtin
      # Whether this is a parser-supplied entry materialized by a generated
      # spec. Its Rust field <tt>SpecFlag::builtin</tt>
      # (<tt>src/spec/flag.rs:326</tt>), +true+ or +false+.

      ##
      # :method: to_s
      # The flag as a spec writes it. Mirrors <tt>impl Display for
      # SpecFlag</tt> (<tt>src/spec/flag.rs:1644-1648</tt>).

      ##
      # :method: debug
      # usage's derived +Debug+ text, formatted by Rust. +inspect+ stays
      # Ruby's.

      ##
      # :method: allow_hyphen_values
      # Whether the flag's value may start with a dash: its argument's
      # +double_dash+ is SpecDoubleDashChoices::Automatic. Mirrors
      # <tt>SpecFlag::allow_hyphen_values</tt>
      # (<tt>src/spec/flag.rs:896-900</tt>).

      ##
      # :method: ==
      # Whether +other+ is a flag with the same name, as usage's +PartialEq+
      # compares.

      ##
      # :method: eql?
      # As #==, so flags of one name are one Hash key.

      ##
      # :method: hash
      # A hash code of the flag's name, from Rust's +Hash+.

      # The flag a spec's +flag+ line declares in +text+, such as
      # <tt>"-f --force"</tt>. Mirrors <tt>impl FromStr for SpecFlag</tt>
      # (<tt>src/spec/flag.rs:1259-1404</tt>); raises Error::UsageErr for
      # text that declares no flag.
      #
      # [text] String.
      def self.from_str(text)
        Arguments.settle(Native.flag_from_str(Arguments.string(text)))
      end

      # The environment variables the flag reads, in precedence order: +env+,
      # then +env_fallback+, then +deprecated_env+, as an Enumerator of
      # Strings. Mirrors <tt>SpecFlag::env_names</tt>
      # (<tt>src/spec/flag.rs:339-346</tt>).
      def env_names
        Native.flag_env_names(self).each
      end
    end

    # What a flag does when given: sets its value, or prints help or the
    # version. Mirrors usage's +SpecFlagAction+
    # (<tt>src/spec/flag.rs:23-62</tt>).
    class SpecFlagAction
      extend Model::FieldlessEnum
      include Model::Variant

      variants :Set, :Help, :HelpShort, :HelpLong, :HelpAll, :Version

      # The default action, Set. Mirrors the derived +Default+.
      def self.default
        _ = native_default
      end

      # The action's word in a spec. Mirrors <tt>SpecFlagAction::as_str</tt>
      # (<tt>src/spec/flag.rs:47-58</tt>).
      def as_str
        native(:as_str)
      end
    end

    # A flag that +requires_if+ names: required when this one has +value+.
    # Mirrors usage's +SpecRequiresIf+ (<tt>src/spec/flag.rs:64-71</tt>).
    class SpecRequiresIf < Data.define(:value, :requires)
      ##
      # usage's derived +Debug+ text, formatted by Rust.
      def debug
        Native.data_debug("SpecRequiresIf", [value, requires])
      end
    end

    # A default that applies when +selector+ matches, as +default_if+ declares
    # it. Mirrors usage's +SpecDefaultIf+ (<tt>src/spec/flag.rs:85-96</tt>).
    class SpecDefaultIf < Data.define(:selector, :when, :value)
      ##
      # usage's derived +Debug+ text, formatted by Rust.
      def debug
        Native.data_debug("SpecDefaultIf", [selector, self.when, value])
      end
    end

    class Spec
      # Rust's module <tt>usage::spec::flag</tt>.
      module Flag
        # The same class as Ferro::Usage::SpecFlag.
        SpecFlag = Usage::SpecFlag

        # The same class as Ferro::Usage::SpecFlagAction.
        SpecFlagAction = Usage::SpecFlagAction

        # The same class as Ferro::Usage::SpecRequiresIf.
        SpecRequiresIf = Usage::SpecRequiresIf

        # The same class as Ferro::Usage::SpecDefaultIf.
        SpecDefaultIf = Usage::SpecDefaultIf
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
