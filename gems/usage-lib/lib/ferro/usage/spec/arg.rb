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
    # SPDX-SnippetComment: SpecArg and its companions, usage-lib 7.4.1 src/spec/arg.rs:16-1183
    #++

    # A positional argument a command takes, such as <tt><file></tt> or
    # <tt>[args]...</tt>, as a spec declares it with +arg+.
    #
    # Arguments compare by name alone, as usage's +PartialEq+ and +Hash+ do
    # (<tt>src/spec/arg.rs:1172-1182</tt>). An argument is frozen and has no
    # +new+: read one from a spec, or with SpecArg.from_str or SpecArg.from.
    #
    # Mirrors usage's +SpecArg+ (<tt>src/spec/arg.rs:61-210</tt>).
    #
    # === Example
    #
    #  arg = Ferro::Usage::SpecArg.from_str("[args]...")
    #  arg.name     # => "args"
    #  arg.required # => false
    #  arg.var      # => true
    class SpecArg
      include Model::Owned
      private_class_method :new, :allocate

      ##
      # :singleton-method: default
      # usage's +Default+ for +SpecArg+, a value of the caller's own
      # (plan 026, decision 3).

      ##
      # :attr_accessor: name
      # Name of the argument (used in help text). Its Rust field
      # <tt>SpecArg::name</tt> (<tt>src/spec/arg.rs:65</tt>), a String.

      ##
      # :attr_accessor: sigil
      # Prefix that classifies this positional independently of declaration
      # order. Its Rust field <tt>SpecArg::sigil</tt>
      # (<tt>src/spec/arg.rs:68</tt>), a String, or +nil+.

      ##
      # :attr_accessor: value_names
      # Ordered placeholders for a fixed-arity value, such as +START+ and
      # +END+. Its Rust field <tt>SpecArg::value_names</tt>
      # (<tt>src/spec/arg.rs:72</tt>), an Array of Strings.

      ##
      # :attr_accessor: usage
      # Generated usage string (e.g., "<file>" or "file"), as usage stored
      # it. Its Rust field <tt>SpecArg::usage</tt> (<tt>src/spec/arg.rs:74</tt>),
      # a String. SpecArg.usage computes the string from the argument as it is.

      ##
      # :singleton-method: usage
      # call-seq: usage(arg) -> String
      #
      # The usage string of +arg+, computed from its other fields as
      # usage's <tt>SpecArg::usage</tt> does (<tt>src/spec/arg.rs:538-590</tt>). The
      # instance method #usage reads the field of the same name, which holds
      # what usage stored when it read the value and does not follow a later
      # change through a writer; this answers for the value as it is now.
      #
      # It is a class method that takes the arg, because Ruby cannot hold
      # a field reader and a method of one name that both take no argument,
      # and the field keeps the name. Rust's fully qualified call
      # <tt>SpecArg::usage(&arg)</tt> is the call
      # <tt>SpecArg.usage(arg)</tt>.
      #
      # [arg] SpecArg.

      ##
      # :attr_accessor: help
      # Short help text shown in command listings. Its Rust field
      # <tt>SpecArg::help</tt> (<tt>src/spec/arg.rs:77</tt>), a String, or
      # +nil+.

      ##
      # :attr_accessor: help_long
      # Extended help text shown with --help. Its Rust field
      # <tt>SpecArg::help_long</tt> (<tt>src/spec/arg.rs:80</tt>), a String,
      # or +nil+.

      ##
      # :attr_accessor: help_md
      # Markdown-formatted help text. Its Rust field <tt>SpecArg::help_md</tt>
      # (<tt>src/spec/arg.rs:83</tt>), a String, or +nil+.

      ##
      # :attr_accessor: admonitions
      # Structured notes and warnings, in presentation order. Its Rust field
      # <tt>SpecArg::admonitions</tt> (<tt>src/spec/arg.rs:86</tt>), an Array
      # of #SpecAdmonition values.

      ##
      # :attr_accessor: help_first_line
      # First line of help text (auto-generated). Its Rust field
      # <tt>SpecArg::help_first_line</tt> (<tt>src/spec/arg.rs:89</tt>), a
      # String, or +nil+.

      ##
      # :attr_accessor: required
      # Whether this argument must be provided. Its Rust field
      # <tt>SpecArg::required</tt> (<tt>src/spec/arg.rs:91</tt>), +true+ or
      # +false+.

      ##
      # :attr_accessor: double_dash
      # How to handle the "--" separator. Its Rust field
      # <tt>SpecArg::double_dash</tt> (<tt>src/spec/arg.rs:93</tt>), a
      # #SpecDoubleDashChoices.

      ##
      # :attr_accessor: var
      # Whether this argument accepts multiple values. Its Rust field
      # <tt>SpecArg::var</tt> (<tt>src/spec/arg.rs:96</tt>), +true+ or
      # +false+.

      ##
      # :attr_accessor: var_min
      # Minimum number of values for variadic arguments. Its Rust field
      # <tt>SpecArg::var_min</tt> (<tt>src/spec/arg.rs:99</tt>), an Integer,
      # or +nil+.

      ##
      # :attr_accessor: var_max
      # Maximum number of values for variadic arguments. Its Rust field
      # <tt>SpecArg::var_max</tt> (<tt>src/spec/arg.rs:102</tt>), an Integer,
      # or +nil+.

      ##
      # :attr_accessor: delimiter
      # The character a single word is split on to produce several values. Its
      # Rust field <tt>SpecArg::delimiter</tt> (<tt>src/spec/arg.rs:110</tt>),
      # a String of one character, or +nil+.

      ##
      # :attr_accessor: allow_negative_numbers
      # Accept negative numeric tokens without accepting arbitrary
      # dash-prefixed words. Its Rust field
      # <tt>SpecArg::allow_negative_numbers</tt>
      # (<tt>src/spec/arg.rs:113</tt>), +true+ or +false+.

      ##
      # :attr_accessor: value_terminator
      # End this variadic argument when this token is seen, without binding
      # it. Its Rust field <tt>SpecArg::value_terminator</tt>
      # (<tt>src/spec/arg.rs:116</tt>), a String, or +nil+.

      ##
      # :attr_accessor: hide
      # Whether to hide this argument from help output. Its Rust field
      # <tt>SpecArg::hide</tt> (<tt>src/spec/arg.rs:118</tt>), +true+ or
      # +false+.

      ##
      # :attr_accessor: hide_default_value
      # Hide the default annotation while keeping the default behavior. Its
      # Rust field <tt>SpecArg::hide_default_value</tt>
      # (<tt>src/spec/arg.rs:121</tt>), +true+ or +false+.

      ##
      # :attr_accessor: hide_env
      # Hide the environment annotation entirely. Its Rust field
      # <tt>SpecArg::hide_env</tt> (<tt>src/spec/arg.rs:124</tt>), +true+ or
      # +false+.

      ##
      # :attr_accessor: hide_env_values
      # Hide an environment value while retaining its variable name. Its Rust
      # field <tt>SpecArg::hide_env_values</tt>
      # (<tt>src/spec/arg.rs:127</tt>), +true+ or +false+.

      ##
      # :attr_accessor: hide_possible_values
      # Hide possible values from help without changing validation. Its Rust
      # field <tt>SpecArg::hide_possible_values</tt>
      # (<tt>src/spec/arg.rs:130</tt>), +true+ or +false+.

      ##
      # :attr_accessor: hide_short_help
      # Hide this argument only from short help. Its Rust field
      # <tt>SpecArg::hide_short_help</tt> (<tt>src/spec/arg.rs:133</tt>),
      # +true+ or +false+.

      ##
      # :attr_accessor: hide_long_help
      # Hide this argument only from long help. Its Rust field
      # <tt>SpecArg::hide_long_help</tt> (<tt>src/spec/arg.rs:136</tt>),
      # +true+ or +false+.

      ##
      # :attr_accessor: conflicts
      # Arguments and flags that cannot be given alongside this positional.
      # Its Rust field <tt>SpecArg::conflicts</tt>
      # (<tt>src/spec/arg.rs:142</tt>), an Array of Strings.

      ##
      # :attr_accessor: requires
      # Arguments that must also be present when this positional is present.
      # Its Rust field <tt>SpecArg::requires</tt>
      # (<tt>src/spec/arg.rs:145</tt>), an Array of Strings.

      ##
      # :attr_accessor: required_if
      # Presence conditions, any one of which makes this positional required.
      # Its Rust field <tt>SpecArg::required_if</tt>
      # (<tt>src/spec/arg.rs:148</tt>), an Array of Strings.

      ##
      # :attr_accessor: required_if_eq
      # Value conditions, any one of which makes this positional required. Its
      # Rust field <tt>SpecArg::required_if_eq</tt>
      # (<tt>src/spec/arg.rs:151</tt>), an Array of #SpecRequiredIfEq values.

      ##
      # :attr_accessor: required_if_eq_all
      # Value conditions which must all match to make this positional
      # required. Its Rust field <tt>SpecArg::required_if_eq_all</tt>
      # (<tt>src/spec/arg.rs:154</tt>), an Array of #SpecRequiredIfEq values.

      ##
      # :attr_accessor: required_unless
      # Any present selector waives this positional's requirement. Its Rust
      # field <tt>SpecArg::required_unless</tt>
      # (<tt>src/spec/arg.rs:157</tt>), an Array of Strings.

      ##
      # :attr_accessor: required_unless_all
      # Only the presence of every selector waives this positional's
      # requirement. Its Rust field <tt>SpecArg::required_unless_all</tt>
      # (<tt>src/spec/arg.rs:160</tt>), an Array of Strings.

      ##
      # :attr_accessor: default
      # Default value(s) if the argument is not provided. Its Rust field
      # <tt>SpecArg::default</tt> (<tt>src/spec/arg.rs:163</tt>), an Array of
      # Strings.

      ##
      # :attr_accessor: choices
      # Valid choices for this argument. Its Rust field
      # <tt>SpecArg::choices</tt> (<tt>src/spec/arg.rs:166</tt>), a
      # #SpecChoices, or +nil+.

      ##
      # :attr_accessor: validate
      # A portable expr expression that must return true for each raw value.
      # Its Rust field <tt>SpecArg::validate</tt>
      # (<tt>src/spec/arg.rs:169</tt>), a String, or +nil+.

      ##
      # :attr_accessor: validate_error
      # Message reported when +SpecArg::validate+ returns false. Its Rust
      # field <tt>SpecArg::validate_error</tt> (<tt>src/spec/arg.rs:172</tt>),
      # a String, or +nil+.

      ##
      # :attr_accessor: effect
      # Raises the effect of the command when this argument is supplied. Its
      # Rust field <tt>SpecArg::effect</tt> (<tt>src/spec/arg.rs:176</tt>), a
      # #SpecCommandEffect, or +nil+.

      ##
      # :attr_accessor: env
      # Environment variable that can provide this argument's value. Its Rust
      # field <tt>SpecArg::env</tt> (<tt>src/spec/arg.rs:179</tt>), a String,
      # or +nil+.

      ##
      # :attr_accessor: env_fallback
      # Additional environment variables, consulted in declaration order. Its
      # Rust field <tt>SpecArg::env_fallback</tt>
      # (<tt>src/spec/arg.rs:182</tt>), an Array of Strings.

      ##
      # :attr_accessor: deprecated_env
      # Deprecated environment aliases, consulted after ordinary fallbacks.
      # Its Rust field <tt>SpecArg::deprecated_env</tt>
      # (<tt>src/spec/arg.rs:185</tt>), an Array of Strings.

      ##
      # :attr_accessor: help_heading
      # Heading this argument is listed under in help output. Its Rust field
      # <tt>SpecArg::help_heading</tt> (<tt>src/spec/arg.rs:189</tt>), a
      # String, or +nil+.

      ##
      # :attr_accessor: surface
      # Named audience or contract surface this argument belongs to. Its Rust
      # field <tt>SpecArg::surface</tt> (<tt>src/spec/arg.rs:194</tt>), a
      # String, or +nil+.

      ##
      # :attr_accessor: available_if
      # Conditions under which this argument is available, in declaration
      # order. Its Rust field <tt>SpecArg::available_if</tt>
      # (<tt>src/spec/arg.rs:199</tt>), an Array of Strings.

      ##
      # :attr_accessor: display_order
      # Explicit placement within its help section. Its Rust field
      # <tt>SpecArg::display_order</tt> (<tt>src/spec/arg.rs:202</tt>), an
      # Integer, or +nil+.

      ##
      # :attr_accessor: complete
      # A completer written inside this argument's own +arg+ node. Its Rust
      # field <tt>SpecArg::complete</tt> (<tt>src/spec/arg.rs:209</tt>), a
      # #SpecComplete, or +nil+.

      ##
      # :method: to_s
      # The argument as a spec writes it. Mirrors <tt>impl Display for
      # SpecArg</tt> (<tt>src/spec/arg.rs:1167-1171</tt>).

      ##
      # :method: debug
      # usage's derived +Debug+ text, formatted by Rust. +inspect+ stays
      # Ruby's.

      ##
      # :method: ==
      # Whether +other+ is an argument with the same name, as usage's
      # +PartialEq+ compares.

      ##
      # :method: eql?
      # As #==, so arguments of one name are one Hash key.

      ##
      # :method: hash
      # A hash code of the argument's name, from Rust's +Hash+.

      # The argument a spec's +arg+ line declares in +text+, such as
      # <tt>"<file>"</tt>. Mirrors <tt>impl FromStr for SpecArg</tt>
      # (<tt>src/spec/arg.rs:890-935</tt>), which refuses a fixed-arity list that
      # mixes required and optional placeholders with
      # Error::UsageErr::InvalidInput.
      #
      # [text] String.
      def self.from_str(text)
        Arguments.settle(Native.arg_from_str(Arguments.string(text)))
      end

      # The argument +text+ declares, as SpecArg.from_str reads it but without
      # its check. Mirrors <tt>From<&str> for SpecArg</tt>
      # (<tt>src/spec/arg.rs:804-889</tt>).
      #
      # [text] String.
      def self.from(text)
        Native.arg_from(Arguments.string(text))
      end

      # The environment variables the argument reads, in precedence order, as
      # an Enumerator of Strings. Mirrors <tt>SpecArg::env_names</tt>
      # (<tt>src/spec/arg.rs:218-225</tt>).
      def env_names
        Native.arg_env_names(self).each
      end
    end

    # An argument or flag required when +selector+ has +value+:
    # +required_if_eq+. Mirrors usage's +SpecRequiredIfEq+
    # (<tt>src/spec/arg.rs:18-23</tt>).
    class SpecRequiredIfEq < Data.define(:selector, :value)
      ##
      # usage's derived +Debug+ text, formatted by Rust.
      def debug
        Native.data_debug("SpecRequiredIfEq", [selector, value])
      end
    end

    # Where an argument stands toward <tt>--</tt>: anywhere (Automatic, the
    # default), Optional, only after it (Required), or keeping <tt>--</tt> as
    # a value (Preserve). Mirrors usage's +SpecDoubleDashChoices+
    # (<tt>src/spec/arg.rs:24-43</tt>).
    class SpecDoubleDashChoices
      extend Model::FieldlessEnum
      include Model::Variant

      variants :Automatic, :Optional, :Required, :Preserve

      # The default, Optional. Mirrors the derived +Default+.
      def self.default
        _ = native_default
      end

      # The variant whose word is +text+, such as <tt>"required"</tt>, or
      # Error::EnumParseError. Mirrors its +FromStr+.
      #
      # [text] String.
      def self.from_str(text)
        _ = native_from_str(text)
      end

      # The variant's word, such as <tt>"required"</tt>. Mirrors its +Display+.
      def to_s
        native(:to_s)
      end
    end

    class Spec
      # Rust's module <tt>usage::spec::arg</tt>.
      module Arg
        # The same class as Ferro::Usage::SpecArg.
        SpecArg = Usage::SpecArg

        # The same class as Ferro::Usage::SpecRequiredIfEq.
        SpecRequiredIfEq = Usage::SpecRequiredIfEq

        # The same class as Ferro::Usage::SpecDoubleDashChoices.
        SpecDoubleDashChoices = Usage::SpecDoubleDashChoices
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
