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
    # SPDX-SnippetComment: the config model of usage-lib 7.4.1 src/spec/config.rs,
    #   its doc comments
    #++

    class Spec
      # Rust's module <tt>usage::spec::config</tt>: the config model a spec's
      # +config+ block declares (plan 026, decision 7).
      module Config
        # The config a program reads, besides its command line: each
        # property by its dotted path, where values come from, and
        # the files that hold them. Its readers answer frozen copies
        # and its writers replace a field, as the rest of the spec
        # model's do (plan 026, decision 1). Mirrors usage's
        # +SpecConfig+ (<tt>src/spec/config.rs:203</tt>).
        class SpecConfig
          include Model::Owned
          private_class_method :allocate

          ##
          # :singleton-method: default
          # usage's +Default+ for +SpecConfig+, a value of the caller's own.

          ##
          # :singleton-method: new
          # :call-seq: new(props)
          #
          # A config of +props+, a Hash of each property's dotted path to its
          # SpecConfigProp, with no sources or files. Mirrors
          # <tt>SpecConfig::new</tt> (<tt>src/spec/config.rs:313-320</tt>).

          ##
          # :method: is_empty
          # Whether the config declares no property, source, or file. Mirrors
          # <tt>SpecConfig::is_empty</tt> (<tt>src/spec/config.rs:396-404</tt>).

          ##
          # :attr_accessor: props
          # Its Rust field <tt>SpecConfig::props</tt>
          # (<tt>src/spec/config.rs:204</tt>), a Hash of String
          # keys, sorted, to SpecConfigProp values.

          ##
          # :attr_accessor: sources
          # Source kinds this CLI reads that usage knows nothing
          # about — a git config, a pkl file, an <tt>.npmrc</tt>.
          # Declared so docs can say where a setting comes from
          # without usage having to understand the source itself.
          # Its Rust field <tt>SpecConfig::sources</tt>
          # (<tt>src/spec/config.rs:208</tt>), a Hash of String
          # keys, sorted, to SpecConfigSource values.

          ##
          # :attr_accessor: files
          # Config file locations, in ascending precedence: the
          # last one named wins. This is the rc-style chain that
          # docs have to describe and a resolver has to walk. Its
          # Rust field <tt>SpecConfig::files</tt>
          # (<tt>src/spec/config.rs:211</tt>), an Array of
          # SpecConfigFiles.

          ##
          # :method: debug
          # usage's derived +Debug+ text, formatted by Rust.

          ##
          # :method: ==
          # Whether +other+ holds an equal value, as usage's derived
          # +PartialEq+ compares.
        end

        # A place a property's value comes from, by name, with hints
        # for its documentation. Its readers answer frozen copies
        # and its writers replace a field, as the rest of the spec
        # model's do (plan 026, decision 1). Mirrors usage's
        # +SpecConfigSource+ (<tt>src/spec/config.rs:221</tt>).
        class SpecConfigSource
          include Model::Owned
          private_class_method :new, :allocate

          ##
          # :singleton-method: default
          # usage's +Default+ for +SpecConfigSource+, a value of the caller's own.

          ##
          # :attr_accessor: name
          # What to call it in prose: "git config", "hk.pkl". Its
          # Rust field <tt>SpecConfigSource::name</tt>
          # (<tt>src/spec/config.rs:223</tt>), a String, or +nil+.

          ##
          # :attr_accessor: doc_hint
          # How to describe reading a setting from it: "git config
          # <tt>{key}</tt>". Its Rust field
          # <tt>SpecConfigSource::doc_hint</tt>
          # (<tt>src/spec/config.rs:225</tt>), a String, or +nil+.

          ##
          # :attr_accessor: set_hint
          # How to describe writing one: "git config {key}
          # {value}". Its Rust field
          # <tt>SpecConfigSource::set_hint</tt>
          # (<tt>src/spec/config.rs:227</tt>), a String, or +nil+.

          ##
          # :method: debug
          # usage's derived +Debug+ text, formatted by Rust.

          ##
          # :method: ==
          # Whether +other+ holds an equal value, as usage's derived
          # +PartialEq+ compares.
        end

        # A file the program reads config from. Its readers answer
        # frozen copies and its writers replace a field, as the rest
        # of the spec model's do (plan 026, decision 1). Mirrors
        # usage's +SpecConfigFile+
        # (<tt>src/spec/config.rs:233</tt>).
        class SpecConfigFile
          include Model::Owned
          private_class_method :new, :allocate

          ##
          # :singleton-method: default
          # usage's +Default+ for +SpecConfigFile+, a value of the caller's own.

          ##
          # :attr_accessor: path
          # Its Rust field <tt>SpecConfigFile::path</tt>
          # (<tt>src/spec/config.rs:234</tt>), a String.

          ##
          # :attr_accessor: findup
          # Whether to look for this name in the current directory
          # and every parent. Its Rust field
          # <tt>SpecConfigFile::findup</tt>
          # (<tt>src/spec/config.rs:236</tt>), +true+ or +false+.

          ##
          # :attr_accessor: scope
          # Which class of file this is. <tt>Project</tt> files
          # are the ones a repository can carry, and so the ones a
          # <tt>scope="global"</tt> setting refuses to be read
          # from. Its Rust field <tt>SpecConfigFile::scope</tt>
          # (<tt>src/spec/config.rs:239</tt>), a
          # #SpecConfigFileScope.

          ##
          # :attr_accessor: format
          # The format, when the extension does not say: "toml",
          # "json", "yaml". Its Rust field
          # <tt>SpecConfigFile::format</tt>
          # (<tt>src/spec/config.rs:241</tt>), a String, or +nil+.

          ##
          # :method: debug
          # usage's derived +Debug+ text, formatted by Rust.

          ##
          # :method: ==
          # Whether +other+ holds an equal value, as usage's derived
          # +PartialEq+ compares.
        end

        # One of a property's allowed values. usage gives it no
        # +Default+ and no constructor, so Ruby reads one from a
        # spec and copies it. Its readers answer frozen copies and
        # its writers replace a field, as the rest of the spec
        # model's do (plan 026, decision 1). Mirrors usage's
        # +SpecConfigChoice+ (<tt>src/spec/config.rs:307</tt>).
        class SpecConfigChoice
          include Model::Owned
          private_class_method :new, :allocate

          ##
          # :attr_accessor: value
          # Its Rust field <tt>SpecConfigChoice::value</tt>
          # (<tt>src/spec/config.rs:308</tt>), a #SpecConfigValue.

          ##
          # :attr_accessor: help
          # Its Rust field <tt>SpecConfigChoice::help</tt>
          # (<tt>src/spec/config.rs:309</tt>), a String, or +nil+.

          ##
          # :method: debug
          # usage's derived +Debug+ text, formatted by Rust.

          ##
          # :method: ==
          # Whether +other+ holds an equal value, as usage's derived
          # +PartialEq+ compares.
        end

        # One config property: its type, default, where it is read
        # from, and its documentation. Its readers answer frozen
        # copies and its writers replace a field, as the rest of the
        # spec model's do (plan 026, decision 1). Mirrors usage's
        # +SpecConfigProp+ (<tt>src/spec/config.rs:408</tt>).
        class SpecConfigProp
          include Model::Owned
          private_class_method :allocate

          ##
          # :singleton-method: default
          # usage's +Default+ for +SpecConfigProp+, a value of the caller's own.

          ##
          # :singleton-method: new
          # A property with usage's defaults. Mirrors <tt>SpecConfigProp::new</tt>
          # (<tt>src/spec/config.rs:475-484</tt>).

          ##
          # :method: deprecated_env
          # :call-seq: deprecated_env(env)
          #
          # Adds +env+ as a variable the property is still read from, with a
          # warning, and answers the property. Mirrors usage's builder method
          # <tt>SpecConfigProp::deprecated_env</tt> (<tt>src/spec/config.rs:496-500</tt>).

          ##
          # :method: default_value
          # :call-seq: default_value(default)
          #
          # Sets the default and answers the property. +default+ is a
          # SpecConfigValue, or +true+, +false+, an Integer, a Float, or a
          # String, as Rust's <tt>impl Into<SpecConfigValue></tt> takes them.
          # Mirrors <tt>SpecConfigProp::default_value</tt>
          # (<tt>src/spec/config.rs:508-512</tt>).

          ##
          # :attr_accessor: optional
          # Whether absence is a legitimate resolved value.
          # <tt>None</tt> keeps the inferred rule: an
          # <tt>option<T></tt> or a property without a default is
          # optional. An explicit value lets a registry state the
          # contract instead of relying on that inference. Its
          # Rust field <tt>SpecConfigProp::optional</tt>
          # (<tt>src/spec/config.rs:415</tt>), +true+ or +false+,
          # or +nil+.

          ##
          # :attr_accessor: aliases
          # Equivalent config keys accepted without a deprecation
          # warning. Its Rust field
          # <tt>SpecConfigProp::aliases</tt>
          # (<tt>src/spec/config.rs:418</tt>), an Array of
          # Strings.

          ##
          # :attr_accessor: default
          # Its Rust field <tt>SpecConfigProp::default</tt>
          # (<tt>src/spec/config.rs:419</tt>), a #SpecConfigValue,
          # or +nil+.

          ##
          # :attr_accessor: default_note
          # Its Rust field <tt>SpecConfigProp::default_note</tt>
          # (<tt>src/spec/config.rs:420</tt>), a String, or +nil+.

          ##
          # :attr_accessor: data_type
          # The old five-value type, kept so a spec written
          # against it still means what it said. <tt>type</tt> is
          # the one to write now; this is set from it where the
          # two overlap, so a consumer reading either sees the
          # same thing. Its Rust field
          # <tt>SpecConfigProp::data_type</tt>
          # (<tt>src/spec/config.rs:425</tt>), a #SpecDataTypes.

          ##
          # :attr_accessor: value_type
          # The type, in the expression grammar:
          # <tt>list<string></tt>, <tt>option<path></tt>,
          # <tt>bool|string</tt>. Its Rust field
          # <tt>SpecConfigProp::value_type</tt>
          # (<tt>src/spec/config.rs:427</tt>), a #SpecConfigType,
          # or +nil+.

          ##
          # :attr_writer: env
          # The first environment variable, kept for the specs
          # that wrote <tt>env=</tt>. Its Rust field
          # <tt>SpecConfigProp::env</tt>
          # (<tt>src/spec/config.rs:429</tt>), a String, or +nil+.

          ##
          # :method: env
          # :call-seq:
          #   env -> value
          #   env(env) -> self
          #
          # With no argument, the field +env+. With one, usage's
          # builder method <tt>SpecConfigProp::env</tt>, which
          # sets it and answers the property (plan 026, decision
          # 5).

          ##
          # :attr_accessor: envs
          # Every environment variable that sets this, highest
          # precedence first. Its Rust field
          # <tt>SpecConfigProp::envs</tt>
          # (<tt>src/spec/config.rs:431</tt>), an Array of
          # Strings.

          ##
          # :attr_accessor: deprecated_envs
          # Environment aliases still read after current names,
          # with a deprecation warning. Its Rust field
          # <tt>SpecConfigProp::deprecated_envs</tt>
          # (<tt>src/spec/config.rs:434</tt>), an Array of
          # Strings.

          ##
          # :attr_accessor: cli
          # Flags that set this, as declared elsewhere in the
          # spec. Its Rust field <tt>SpecConfigProp::cli</tt>
          # (<tt>src/spec/config.rs:436</tt>), an Array of
          # Strings.

          ##
          # :attr_accessor: bindings
          # Keys this setting has in a custom source kind, by kind
          # name. Its Rust field <tt>SpecConfigProp::bindings</tt>
          # (<tt>src/spec/config.rs:438</tt>), a Hash of String
          # keys, sorted, to Vec<String> values.

          ##
          # :attr_writer: help
          # Its Rust field <tt>SpecConfigProp::help</tt>
          # (<tt>src/spec/config.rs:439</tt>), a String, or +nil+.

          ##
          # :method: help
          # :call-seq:
          #   help -> value
          #   help(help) -> self
          #
          # With no argument, the field +help+. With one, usage's
          # builder method <tt>SpecConfigProp::help</tt>, which
          # sets it and answers the property (plan 026, decision
          # 5).

          ##
          # :attr_accessor: long_help
          # Its Rust field <tt>SpecConfigProp::long_help</tt>
          # (<tt>src/spec/config.rs:440</tt>), a String, or +nil+.

          ##
          # :attr_accessor: help_heading
          # The section to list this under in generated docs. Its
          # Rust field <tt>SpecConfigProp::help_heading</tt>
          # (<tt>src/spec/config.rs:442</tt>), a String, or +nil+.

          ##
          # :attr_accessor: choices
          # Its Rust field <tt>SpecConfigProp::choices</tt>
          # (<tt>src/spec/config.rs:443</tt>), an Array of
          # SpecConfigChoices.

          ##
          # :attr_accessor: merge
          # Its Rust field <tt>SpecConfigProp::merge</tt>
          # (<tt>src/spec/config.rs:444</tt>), a #SpecConfigMerge.

          ##
          # :attr_accessor: scope
          # Its Rust field <tt>SpecConfigProp::scope</tt>
          # (<tt>src/spec/config.rs:445</tt>), a #SpecConfigScope.

          ##
          # :attr_accessor: deprecated
          # Its Rust field <tt>SpecConfigProp::deprecated</tt>
          # (<tt>src/spec/config.rs:446</tt>), a String, or +nil+.

          ##
          # :attr_accessor: deprecated_warn_at
          # Its Rust field
          # <tt>SpecConfigProp::deprecated_warn_at</tt>
          # (<tt>src/spec/config.rs:447</tt>), a String, or +nil+.

          ##
          # :attr_accessor: deprecated_remove_at
          # Its Rust field
          # <tt>SpecConfigProp::deprecated_remove_at</tt>
          # (<tt>src/spec/config.rs:448</tt>), a String, or +nil+.

          ##
          # :attr_accessor: renamed_to
          # The property that replaces this one, so a value
          # arriving under the old name can be folded into the new
          # one rather than ignored. Its Rust field
          # <tt>SpecConfigProp::renamed_to</tt>
          # (<tt>src/spec/config.rs:451</tt>), a String, or +nil+.

          ##
          # :attr_accessor: hide
          # Keep it out of docs and completions. Its Rust field
          # <tt>SpecConfigProp::hide</tt>
          # (<tt>src/spec/config.rs:453</tt>), +true+ or +false+.

          ##
          # :attr_accessor: since
          # The version that introduced it. Its Rust field
          # <tt>SpecConfigProp::since</tt>
          # (<tt>src/spec/config.rs:455</tt>), a String, or +nil+.

          ##
          # :attr_accessor: parse
          # A named parser for turning one string into this type —
          # <tt>list_by_comma</tt> and friends. Vocabulary rather
          # than code, so any implementation can honor it. Its
          # Rust field <tt>SpecConfigProp::parse</tt>
          # (<tt>src/spec/config.rs:458</tt>), a String, or +nil+.

          ##
          # :attr_accessor: writes_to
          # Where <tt>config set</tt> should write this, when it
          # is not the usual file. Its Rust field
          # <tt>SpecConfigProp::writes_to</tt>
          # (<tt>src/spec/config.rs:460</tt>), a String, or +nil+.

          ##
          # :attr_accessor: examples
          # Its Rust field <tt>SpecConfigProp::examples</tt>
          # (<tt>src/spec/config.rs:461</tt>), an Array of
          # Strings.

          ##
          # :attr_accessor: default_list
          # A list-valued default, which cannot be written as a
          # single property. Typed like the scalar
          # <tt>default</tt>, so <tt>default 1 2 3</tt> for a
          # <tt>list<int></tt> stays three numbers all the way to
          # the JSON schema instead of becoming three strings. Its
          # Rust field <tt>SpecConfigProp::default_list</tt>
          # (<tt>src/spec/config.rs:466</tt>), an Array of
          # SpecConfigValues.

          ##
          # :attr_accessor: extensions
          # Anything a tool needs to carry that usage does not
          # interpret. Preserved in order and written back out, so
          # a registry with tool-private metadata
          # (<tt>mise.rust_type</tt>, <tt>aube.npm_shared</tt>)
          # round-trips through the spec untouched. Its Rust field
          # <tt>SpecConfigProp::extensions</tt>
          # (<tt>src/spec/config.rs:471</tt>), an Array of
          # [String, SpecConfigValue] pairs.

          ##
          # :method: debug
          # usage's derived +Debug+ text, formatted by Rust.

          ##
          # :method: ==
          # Whether +other+ holds an equal value, as usage's derived
          # +PartialEq+ compares.
        end

        # Where a config file sits, and so how far it is trusted:
        # Project, the default, Global, or System. Mirrors usage's
        # +SpecConfigFileScope+ (<tt>src/spec/config.rs:247</tt>).
        class SpecConfigFileScope
          extend Model::FieldlessEnum
          include Model::Variant

          variants :Project, :Global, :System

          # The default, Project. Mirrors the derived +Default+.
          def self.default
            _ = native_default
          end

          # The variant whose word is +text+, or Error::EnumParseError.
          # Mirrors its +FromStr+.
          #
          # [text] String.
          def self.from_str(text)
            _ = native_from_str(text)
          end

          # The variant's word. Mirrors its +Display+.
          def to_s
            native(:to_s)
          end
        end

        # How a property's values combine across sources: Replace,
        # the default, Union, or Deep. Mirrors usage's
        # +SpecConfigMerge+ (<tt>src/spec/config.rs:266</tt>).
        class SpecConfigMerge
          extend Model::FieldlessEnum
          include Model::Variant

          variants :Replace, :Union, :Deep

          # The default, Replace. Mirrors the derived +Default+.
          def self.default
            _ = native_default
          end

          # The variant whose word is +text+, or Error::EnumParseError.
          # Mirrors its +FromStr+.
          #
          # [text] String.
          def self.from_str(text)
            _ = native_from_str(text)
          end

          # The variant's word. Mirrors its +Display+.
          def to_s
            native(:to_s)
          end
        end

        # Which sources a property may be read from: Any, the
        # default, Global, or Env. Mirrors usage's +SpecConfigScope+
        # (<tt>src/spec/config.rs:285</tt>).
        class SpecConfigScope
          extend Model::FieldlessEnum
          include Model::Variant

          variants :Any, :Global, :Env

          # The default, Any. Mirrors the derived +Default+.
          def self.default
            _ = native_default
          end

          # The variant whose word is +text+, or Error::EnumParseError.
          # Mirrors its +FromStr+.
          #
          # [text] String.
          def self.from_str(text)
            _ = native_from_str(text)
          end

          # The variant's word. Mirrors its +Display+.
          def to_s
            native(:to_s)
          end
        end

        # A config value: one of the four tuple variants Bool, Int, Float,
        # and String, each holding its value by position, which
        # #deconstruct and #to_a give back. Values are frozen. Mirrors
        # usage's +SpecConfigValue+ (<tt>src/spec/config.rs:18-25</tt>).
        #
        # === Example
        #
        #   value = Ferro::Usage::Spec::Config::SpecConfigValue.from(1.0)
        #   value.display # => "1.0"
        module SpecConfigValue
          include Model::Positional

          # The value as a human reads it, for docs and help: a Float
          # keeps its point. Mirrors <tt>SpecConfigValue::display</tt>
          # (<tt>src/spec/config.rs:148-169</tt>).
          def display
            Native.config_value_text(_ = self, false)
          end

          # usage's derived +Debug+ text, formatted by Rust.
          def debug
            Native.config_value_text(_ = self, true)
          end

          # The variant for +value+, as usage's five +From+ impls make one
          # (<tt>src/spec/config.rs:171-199</tt>): Bool for +true+ or
          # +false+, Int for an Integer, Float for a Float, String for a
          # String.
          def self.from(value)
            Native.config_value_from(value)
          end

          # A boolean value.
          class Bool
            include SpecConfigValue

            # [value] +true+ or +false+.
            def initialize(value)
              raise TypeError, "wrong argument type #{value.class} (expected true or false)" unless [true, false].include?(value)

              hold(value)
            end
          end

          # An integer value, which Rust holds as an +i64+.
          class Int
            include SpecConfigValue

            # [value] Integer.
            def initialize(value)
              number = Integer(value)
              raise RangeError, "integer #{number} out of range of i64" unless number.bit_length < 64

              hold(number)
            end
          end

          # A floating-point value.
          class Float
            include SpecConfigValue

            # [value] Float.
            def initialize(value)
              raise TypeError, "wrong argument type #{value.class} (expected Float)" unless value.is_a?(::Float)

              hold(value)
            end
          end

          # A text value.
          class String
            include SpecConfigValue

            # [value] String.
            def initialize(value)
              hold(Arguments.string(value).freeze)
            end
          end
        end
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
