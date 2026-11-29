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
    # SPDX-SnippetComment: usage-lib 7.4.1's go, src/go/mod.rs:1-100, :1786-1796,
    #   and src/go/types.rs:1-45
    #++

    # A spec's parse tables as Go source: Rust's module <tt>usage::go</tt>,
    # which the usage CLI's <tt>usage generate go</tt> runs.
    #
    # The output is a Go file of package-level variables that usage's Go
    # library parses a command line with, to check in beside the program.
    # It holds no help text.
    #
    # Where usage answers Rust's <tt>Result<T, String></tt>, as
    # Go.generate_with_types does, Ruby raises +RuntimeError+ with usage's
    # message, as <tt>raise "message"</tt> does, since usage gives the
    # error no type.
    #
    # === Example
    #
    #   File.write("cli_gen.go", Ferro::Usage::Go.generate(spec, Ferro::Usage::Go::GoOptions.new(package: "cli")))
    module Go
      # How to emit. Mirrors usage's +GoOptions+ (<tt>src/go/mod.rs:49-59</tt>),
      # a struct of public fields, so a +Data+ value.
      #
      # [package] String, the Go package clause, or +nil+ for the spec's
      #   +bin+ made into an identifier. One that fails Go.is_valid_package
      #   is made into one.
      class GoOptions < Data.define(:package)
        ##
        # The options usage's derived +Default+ gives: no package.
        def self.default
          new(package: Native.go_options_default)
        end

        # usage's derived +Debug+ text, formatted by Rust.
        def debug
          Native.go_options_debug(package && Arguments.string(package))
        end
      end

      # A Go type Go.generate_with_types gives a value-taking flag or
      # argument: Int, Int64, Uint64, Float64, Bool, or Duration, a
      # <tt>time.Duration</tt>. A variadic one becomes a slice of it.
      # Mirrors usage's <tt>go::ValueType</tt> (<tt>src/go/types.rs:7-45</tt>).
      class ValueType
        extend Model::FieldlessEnum
        include Model::Variant

        variants :Int, :Int64, :Uint64, :Float64, :Bool, :Duration

        # The variant +text+ spells on usage's command line, such as
        # <tt>"int64"</tt> or <tt>"duration"</tt>; else raises
        # +RuntimeError+ with usage's message. Mirrors its +FromStr+
        # (<tt>src/go/types.rs:26-44</tt>).
        #
        # [text] String.
        def self.from_str(text)
          name, message = Native.go_value_type_from_str(Arguments.string(text))
          raise message.to_s unless name

          _ = const_get(name, false)
        end

        # usage's derived +Debug+ text for the variant: its name.
        def debug
          Native.go_value_type_debug(name)
        end
      end

      # The Go source of +spec+'s parse tables. Checks nothing: a spec that
      # both declares +unknown_env+ and mounts commands gets a parser that
      # refuses the mounted commands' variables, which
      # Go.generate_with_types refuses instead. Mirrors <tt>go::generate</tt>
      # (<tt>src/go/mod.rs:61-69</tt>).
      #
      # [spec] Spec.
      # [opts] GoOptions.
      def self.generate(spec, opts)
        Native.go_generate(spec, Go.__send__(:package_of, opts))
      end

      # As Go.generate, with the Go type of each flag and argument
      # +field_types+ names, by the key of its generated constant, such as
      # <tt>{ "FlagTimeout" => ValueType::Duration }</tt>. Raises
      # +RuntimeError+ with usage's message for a key that names no
      # value-taking flag or argument, and for a spec with both
      # +unknown_env+ and a +mount+. Mirrors <tt>go::generate_with_types</tt>
      # (<tt>src/go/mod.rs:71-100</tt>), whose <tt>BTreeMap</tt> Ruby gives
      # as a Hash, in any order.
      #
      # [spec] Spec.
      # [opts] GoOptions.
      # [field_types] Hash of String to ValueType.
      def self.generate_with_types(spec, opts, field_types)
        types = Hash.try_convert(field_types)
        raise TypeError, "no implicit conversion of #{field_types.class} into Hash" unless types

        pairs = types.map do |key, type|
          raise TypeError, "wrong argument type #{type.class} (expected #{ValueType})" unless type.is_a?(ValueType)

          [Arguments.string(key), type.name] #: [String, String]
        end
        source, message = Native.go_generate_with_types(spec, Go.__send__(:package_of, opts), pairs)
        raise message.to_s unless source

        source
      end

      # Whether +name+ can follow +package+ in Go and be imported: ASCII
      # letters, digits, and underscores, not starting with a digit, and no
      # Go keyword, +_+, or +init+. Mirrors <tt>go::is_valid_package</tt>
      # (<tt>src/go/mod.rs:1786-1796</tt>).
      #
      # [name] String.
      def self.is_valid_package(name)
        Native.go_is_valid_package(Arguments.string(name))
      end

      # The package of +opts+, a GoOptions, as the native layer takes it.
      private_class_method def self.package_of(opts)
        raise TypeError, "wrong argument type #{opts.class} (expected #{GoOptions})" unless opts.is_a?(GoOptions)

        opts.package && Arguments.string(opts.package)
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
