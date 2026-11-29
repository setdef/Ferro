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
    # SPDX-SnippetComment: the builders of usage-lib 7.4.1 src/spec/builder.rs,
    #   their doc comments
    #++

    # A builder of a flag, a #SpecFlag. Each method sets what it names and
    # answers the builder, so calls chain as Rust's do; #build answers the
    # SpecFlag and uses the builder up, after which any call raises
    # +IOError+, since Rust's +build+ takes the builder. +dup+ copies an
    # unused builder, as Rust's +Clone+ does. A frozen builder raises
    # +FrozenError+ and is shareable between Ractors; an unfrozen one reaches
    # another Ractor as a copy. SpecFlag.builder answers a new one too. Mirrors
    # usage's
    # +SpecFlagBuilder+ (<tt>src/spec/builder.rs:41-514</tt>; plan 026,
    # decision 4).
    #
    # === Example
    #
    #   flag = Ferro::Usage::SpecFlagBuilder.new.name("verbose").short("v").long("verbose").help("Enable verbose output").build
    #   flag.short # => ["v"]
    class SpecFlagBuilder
      include Model::Owned
      private_class_method :allocate

      ##
      # :singleton-method: new
      # A builder with nothing set. Mirrors <tt>SpecFlagBuilder::new</tt>.

      # usage's derived +Default+ for the builder, which +new+ answers too.
      # Mirrors <tt>SpecFlagBuilder::default</tt>.
      def self.default
        new
      end

      ##
      # :method: build
      # The #SpecFlag built, the caller's own, with what usage derives at
      # the end (its usage line, and a name from its first long or short
      # spelling where none was set). Uses the builder up. Mirrors
      # <tt>SpecFlagBuilder::build</tt>.

      ##
      # :method: debug
      # usage's derived +Debug+ text for the builder, formatted by Rust.

      ##
      # :method: name
      # :call-seq: name(name)
      #
      # Set the flag name. Mirrors <tt>SpecFlagBuilder::name</tt>
      # (<tt>src/spec/builder.rs:54-57</tt>).

      ##
      # :method: short
      # :call-seq: short(c)
      #
      # Add a short flag character (can be called multiple times).
      # Mirrors <tt>SpecFlagBuilder::short</tt>
      # (<tt>src/spec/builder.rs:60-63</tt>).

      ##
      # :method: shorts
      # :call-seq: shorts(chars)
      #
      # Add multiple short flags at once. Mirrors
      # <tt>SpecFlagBuilder::shorts</tt>
      # (<tt>src/spec/builder.rs:66-69</tt>).

      ##
      # :method: long
      # :call-seq: long(name)
      #
      # Add a long flag name (can be called multiple times). Mirrors
      # <tt>SpecFlagBuilder::long</tt>
      # (<tt>src/spec/builder.rs:72-75</tt>).

      ##
      # :method: longs
      # :call-seq: longs(names)
      #
      # Add multiple long flags at once. Mirrors
      # <tt>SpecFlagBuilder::longs</tt>
      # (<tt>src/spec/builder.rs:78-85</tt>).

      ##
      # :method: default_value
      # :call-seq: default_value(value)
      #
      # Add a default value (can be called multiple times for var
      # flags). Mirrors <tt>SpecFlagBuilder::default_value</tt>
      # (<tt>src/spec/builder.rs:88-92</tt>).

      ##
      # :method: default_values
      # :call-seq: default_values(values)
      #
      # Add multiple default values at once. Mirrors
      # <tt>SpecFlagBuilder::default_values</tt>
      # (<tt>src/spec/builder.rs:95-107</tt>).

      ##
      # :method: help
      # :call-seq: help(text)
      #
      # Set help text. Mirrors <tt>SpecFlagBuilder::help</tt>
      # (<tt>src/spec/builder.rs:110-113</tt>).

      ##
      # :method: help_long
      # :call-seq: help_long(text)
      #
      # Set long help text. Mirrors
      # <tt>SpecFlagBuilder::help_long</tt>
      # (<tt>src/spec/builder.rs:116-119</tt>).

      ##
      # :method: help_md
      # :call-seq: help_md(text)
      #
      # Set markdown help text. Mirrors
      # <tt>SpecFlagBuilder::help_md</tt>
      # (<tt>src/spec/builder.rs:122-125</tt>).

      ##
      # :method: note
      # :call-seq: note(text)
      #
      # Add a semantic note rendered in help and generated
      # documentation. Mirrors <tt>SpecFlagBuilder::note</tt>
      # (<tt>src/spec/builder.rs:128-131</tt>).

      ##
      # :method: warning
      # :call-seq: warning(text)
      #
      # Add a semantic warning rendered in help and generated
      # documentation. Mirrors <tt>SpecFlagBuilder::warning</tt>
      # (<tt>src/spec/builder.rs:134-137</tt>).

      ##
      # :method: surface
      # :call-seq: surface(surface)
      #
      # Label the audience or compatibility surface this flag belongs
      # to. Mirrors <tt>SpecFlagBuilder::surface</tt>
      # (<tt>src/spec/builder.rs:140-143</tt>).

      ##
      # :method: available_if
      # :call-seq: available_if(condition)
      #
      # Add a descriptive availability condition. Mirrors
      # <tt>SpecFlagBuilder::available_if</tt>
      # (<tt>src/spec/builder.rs:146-149</tt>).

      ##
      # :method: var
      # :call-seq: var(is_var)
      #
      # Set as variadic (can be specified multiple times). Mirrors
      # <tt>SpecFlagBuilder::var</tt>
      # (<tt>src/spec/builder.rs:152-155</tt>).

      ##
      # :method: var_min
      # :call-seq: var_min(min)
      #
      # Set minimum count for variadic flag. Mirrors
      # <tt>SpecFlagBuilder::var_min</tt>
      # (<tt>src/spec/builder.rs:158-161</tt>).

      ##
      # :method: var_max
      # :call-seq: var_max(max)
      #
      # Set maximum count for variadic flag. Mirrors
      # <tt>SpecFlagBuilder::var_max</tt>
      # (<tt>src/spec/builder.rs:164-167</tt>).

      ##
      # :method: required
      # :call-seq: required(is_required)
      #
      # Set as required. Mirrors <tt>SpecFlagBuilder::required</tt>
      # (<tt>src/spec/builder.rs:170-173</tt>).

      ##
      # :method: required_if
      # :call-seq: required_if(flag)
      #
      # Add a flag whose presence makes this flag required. Mirrors
      # <tt>SpecFlagBuilder::required_if</tt>
      # (<tt>src/spec/builder.rs:176-179</tt>).

      ##
      # :method: required_if_any
      # :call-seq: required_if_any(flags)
      #
      # Add flags whose presence makes this flag required. Mirrors
      # <tt>SpecFlagBuilder::required_if_any</tt>
      # (<tt>src/spec/builder.rs:182-191</tt>).

      ##
      # :method: required_if_eq
      # :call-seq: required_if_eq(selector, value)
      #
      # Add a selector/value condition that makes this flag required.
      # Mirrors <tt>SpecFlagBuilder::required_if_eq</tt>
      # (<tt>src/spec/builder.rs:194-200</tt>).

      ##
      # :method: required_if_eq_all
      # :call-seq: required_if_eq_all(conditions)
      #
      # Set selector/value conditions which must all match to require
      # this flag. Mirrors
      # <tt>SpecFlagBuilder::required_if_eq_all</tt>
      # (<tt>src/spec/builder.rs:203-220</tt>).

      ##
      # :method: required_unless
      # :call-seq: required_unless(flag)
      #
      # Add a flag whose absence makes this flag required. Mirrors
      # <tt>SpecFlagBuilder::required_unless</tt>
      # (<tt>src/spec/builder.rs:223-226</tt>).

      ##
      # :method: required_unless_any
      # :call-seq: required_unless_any(flags)
      #
      # Add flags where the absence of all of them makes this flag
      # required. Mirrors
      # <tt>SpecFlagBuilder::required_unless_any</tt>
      # (<tt>src/spec/builder.rs:229-238</tt>).

      ##
      # :method: required_unless_all
      # :call-seq: required_unless_all(flags)
      #
      # Add selectors which must all be present to waive this flag's
      # requirement. Mirrors
      # <tt>SpecFlagBuilder::required_unless_all</tt>
      # (<tt>src/spec/builder.rs:241-250</tt>).

      ##
      # :method: global
      # :call-seq: global(is_global)
      #
      # Set as global (available to subcommands). Mirrors
      # <tt>SpecFlagBuilder::global</tt>
      # (<tt>src/spec/builder.rs:253-256</tt>).

      ##
      # :method: hide
      # :call-seq: hide(is_hidden)
      #
      # Set as hidden. Mirrors <tt>SpecFlagBuilder::hide</tt>
      # (<tt>src/spec/builder.rs:259-262</tt>).

      ##
      # :method: count
      # :call-seq: count(is_count)
      #
      # Set as count flag. Mirrors <tt>SpecFlagBuilder::count</tt>
      # (<tt>src/spec/builder.rs:265-268</tt>).

      ##
      # :method: allow_hyphen_values
      # :call-seq: allow_hyphen_values(allow)
      #
      # Allow this flag's value to start with <tt>-</tt>. Mirrors
      # <tt>SpecFlagBuilder::allow_hyphen_values</tt>
      # (<tt>src/spec/builder.rs:271-281</tt>).

      ##
      # :method: require_equals
      # :call-seq: require_equals(require)
      #
      # Require <tt>--flag=value</tt> and refuse <tt>--flag
      # value</tt>. Mirrors <tt>SpecFlagBuilder::require_equals</tt>
      # (<tt>src/spec/builder.rs:284-287</tt>).

      ##
      # :method: value_optional
      # :call-seq: value_optional(optional)
      #
      # Allow this flag to be present without a value. Mirrors
      # <tt>SpecFlagBuilder::value_optional</tt>
      # (<tt>src/spec/builder.rs:290-293</tt>).

      ##
      # :method: bool_value
      # :call-seq: bool_value(enabled)
      #
      # Allow <tt>--flag=true</tt> and <tt>--flag=false</tt> on a
      # boolean switch. Mirrors <tt>SpecFlagBuilder::bool_value</tt>
      # (<tt>src/spec/builder.rs:296-299</tt>).

      ##
      # :method: default_missing
      # :call-seq: default_missing(value)
      #
      # Value used when the flag is present but no value is given.
      # Mirrors <tt>SpecFlagBuilder::default_missing</tt>
      # (<tt>src/spec/builder.rs:302-305</tt>).

      ##
      # :method: arg
      # :call-seq: arg(arg)
      #
      # Set the argument spec for flags that take values. Mirrors
      # <tt>SpecFlagBuilder::arg</tt>
      # (<tt>src/spec/builder.rs:308-316</tt>).

      ##
      # :method: negate
      # :call-seq: negate(negate)
      #
      # Set negate string. Mirrors <tt>SpecFlagBuilder::negate</tt>
      # (<tt>src/spec/builder.rs:319-322</tt>).

      ##
      # :method: override_with
      # :call-seq: override_with(flag)
      #
      # Add a flag that this flag mutually overrides. Mirrors
      # <tt>SpecFlagBuilder::override_with</tt>
      # (<tt>src/spec/builder.rs:325-328</tt>).

      ##
      # :method: overrides_with
      # :call-seq: overrides_with(flags)
      #
      # Add flags that this flag mutually overrides. Mirrors
      # <tt>SpecFlagBuilder::overrides_with</tt>
      # (<tt>src/spec/builder.rs:331-340</tt>).

      ##
      # :method: require
      # :call-seq: require(flag)
      #
      # Add a flag that must also be given when this one is. Mirrors
      # <tt>SpecFlagBuilder::require</tt>
      # (<tt>src/spec/builder.rs:343-346</tt>). Call it with a
      # receiver, as Ruby requires for a name that is a private Kernel
      # method.

      ##
      # :method: requires
      # :call-seq: requires(flags)
      #
      # Add flags that must also be given when this one is. Mirrors
      # <tt>SpecFlagBuilder::requires</tt>
      # (<tt>src/spec/builder.rs:349-358</tt>).

      ##
      # :method: requires_if
      # :call-seq: requires_if(value, flag)
      #
      # Add a flag required when this flag is explicitly given
      # <tt>value</tt>. Mirrors <tt>SpecFlagBuilder::requires_if</tt>
      # (<tt>src/spec/builder.rs:361-367</tt>).

      ##
      # :method: requires_ifs
      # :call-seq: requires_ifs(requirements)
      #
      # Add value-conditional flag requirements. Mirrors
      # <tt>SpecFlagBuilder::requires_ifs</tt>
      # (<tt>src/spec/builder.rs:370-387</tt>).

      ##
      # :method: default_if
      # :call-seq: default_if(selector, value)
      #
      # Bind <tt>value</tt> on this flag when <tt>selector</tt> is
      # present.  clap's <tt>default_value_if(id,
      # ArgPredicate::IsPresent, value)</tt>. Mirrors
      # <tt>SpecFlagBuilder::default_if</tt>
      # (<tt>src/spec/builder.rs:392-399</tt>).

      ##
      # :method: default_if_eq
      # :call-seq: default_if_eq(selector, when, value)
      #
      # Bind <tt>value</tt> on this flag when <tt>selector</tt> is
      # explicitly <tt>when</tt>.  clap's <tt>default_value_if(id,
      # ArgPredicate::Equals(when), value)</tt>. Mirrors
      # <tt>SpecFlagBuilder::default_if_eq</tt>
      # (<tt>src/spec/builder.rs:404-416</tt>).

      ##
      # :method: default_ifs
      # :call-seq: default_ifs(conditions)
      #
      # Add several conditional defaults, in first-match-wins order.
      # Mirrors <tt>SpecFlagBuilder::default_ifs</tt>
      # (<tt>src/spec/builder.rs:419-425</tt>).

      ##
      # :method: help_heading
      # :call-seq: help_heading(help_heading)
      #
      # Heading to list this under in help output. Mirrors
      # <tt>SpecFlagBuilder::help_heading</tt>
      # (<tt>src/spec/builder.rs:428-431</tt>).

      ##
      # :method: action
      # :call-seq: action(action)
      #
      # Make this flag request help or version output instead of
      # binding a value. Mirrors <tt>SpecFlagBuilder::action</tt>
      # (<tt>src/spec/builder.rs:434-437</tt>).

      ##
      # :method: env
      # :call-seq: env(env)
      #
      # Sets +env+. Mirrors <tt>SpecFlagBuilder::env</tt>
      # (<tt>src/spec/builder.rs:439-442</tt>).

      ##
      # :method: env_fallback
      # :call-seq: env_fallback(env)
      #
      # Add an environment variable fallback, consulted in declaration
      # order. Mirrors <tt>SpecFlagBuilder::env_fallback</tt>
      # (<tt>src/spec/builder.rs:445-448</tt>).

      ##
      # :method: deprecated_env
      # :call-seq: deprecated_env(env)
      #
      # Add a deprecated environment variable alias. Mirrors
      # <tt>SpecFlagBuilder::deprecated_env</tt>
      # (<tt>src/spec/builder.rs:451-454</tt>).

      ##
      # :method: deprecated
      # :call-seq: deprecated(msg)
      #
      # Set deprecated message. Mirrors
      # <tt>SpecFlagBuilder::deprecated</tt>
      # (<tt>src/spec/builder.rs:457-460</tt>).

      ##
      # :method: deprecated_warn_at
      # :call-seq: deprecated_warn_at(version)
      #
      # Sets +deprecated_warn_at+. Mirrors
      # <tt>SpecFlagBuilder::deprecated_warn_at</tt>
      # (<tt>src/spec/builder.rs:462-465</tt>).

      ##
      # :method: deprecated_remove_at
      # :call-seq: deprecated_remove_at(version)
      #
      # Sets +deprecated_remove_at+. Mirrors
      # <tt>SpecFlagBuilder::deprecated_remove_at</tt>
      # (<tt>src/spec/builder.rs:467-470</tt>).

      ##
      # :method: usage
      # :call-seq: usage(usage)
      #
      # Set the rendered usage string. <tt>build</tt> derives this
      # when unset. Mirrors <tt>SpecFlagBuilder::usage</tt>
      # (<tt>src/spec/builder.rs:473-476</tt>).

      ##
      # :method: help_first_line
      # :call-seq: help_first_line(text)
      #
      # Set the first line of help text. Derived from <tt>help</tt>
      # when unset. Mirrors <tt>SpecFlagBuilder::help_first_line</tt>
      # (<tt>src/spec/builder.rs:479-482</tt>).

      ##
      # :method: effect
      # :call-seq: effect(effect)
      #
      # Raise the command's effect when this flag is supplied. Mirrors
      # <tt>SpecFlagBuilder::effect</tt>
      # (<tt>src/spec/builder.rs:485-488</tt>).
    end

    class SpecFlag
      ##
      # :singleton-method: builder
      # A new #SpecFlagBuilder. Mirrors <tt>SpecFlag::builder</tt>.
    end

    # A builder of an argument, a #SpecArg. Each method sets what it names and
    # answers the builder, so calls chain as Rust's do; #build answers the
    # SpecArg and uses the builder up, after which any call raises
    # +IOError+, since Rust's +build+ takes the builder. +dup+ copies an
    # unused builder, as Rust's +Clone+ does. A frozen builder raises
    # +FrozenError+ and is shareable between Ractors; an unfrozen one reaches
    # another Ractor as a copy. SpecArg.builder answers a new one too. Mirrors
    # usage's
    # +SpecArgBuilder+ (<tt>src/spec/builder.rs:517-852</tt>; plan 026,
    # decision 4).
    #
    # === Example
    #
    #   arg = Ferro::Usage::SpecArgBuilder.new.name("files").var(true).var_min(1).help("Input files").build
    #   arg.var_min # => 1
    class SpecArgBuilder
      include Model::Owned
      private_class_method :allocate

      ##
      # :singleton-method: new
      # A builder with nothing set. Mirrors <tt>SpecArgBuilder::new</tt>.

      # usage's derived +Default+ for the builder, which +new+ answers too.
      # Mirrors <tt>SpecArgBuilder::default</tt>.
      def self.default
        new
      end

      ##
      # :method: build
      # The #SpecArg built, the caller's own, with what usage derives at
      # the end (its usage line, and a name from its first long or short
      # spelling where none was set). Uses the builder up. Mirrors
      # <tt>SpecArgBuilder::build</tt>.

      ##
      # :method: debug
      # usage's derived +Debug+ text for the builder, formatted by Rust.

      ##
      # :method: surface
      # :call-seq: surface(surface)
      #
      # Label the audience or compatibility surface this argument
      # belongs to. Mirrors <tt>SpecArgBuilder::surface</tt>
      # (<tt>src/spec/builder.rs:529-532</tt>).

      ##
      # :method: available_if
      # :call-seq: available_if(condition)
      #
      # Add a descriptive availability condition. Mirrors
      # <tt>SpecArgBuilder::available_if</tt>
      # (<tt>src/spec/builder.rs:535-538</tt>).

      ##
      # :method: name
      # :call-seq: name(name)
      #
      # Set the argument name. Mirrors <tt>SpecArgBuilder::name</tt>
      # (<tt>src/spec/builder.rs:541-544</tt>).

      ##
      # :method: sigil
      # :call-seq: sigil(sigil)
      #
      # Classify this positional by a leading token prefix and strip
      # it on binding. Mirrors <tt>SpecArgBuilder::sigil</tt>
      # (<tt>src/spec/builder.rs:547-550</tt>).

      ##
      # :method: value_names
      # :call-seq: value_names(names)
      #
      # Set the ordered placeholders for a fixed-arity value. Mirrors
      # <tt>SpecArgBuilder::value_names</tt>
      # (<tt>src/spec/builder.rs:553-569</tt>).

      ##
      # :method: default_value
      # :call-seq: default_value(value)
      #
      # Add a default value (can be called multiple times for var
      # args). Mirrors <tt>SpecArgBuilder::default_value</tt>
      # (<tt>src/spec/builder.rs:572-576</tt>).

      ##
      # :method: default_values
      # :call-seq: default_values(values)
      #
      # Add multiple default values at once. Mirrors
      # <tt>SpecArgBuilder::default_values</tt>
      # (<tt>src/spec/builder.rs:579-591</tt>).

      ##
      # :method: help
      # :call-seq: help(text)
      #
      # Set help text. Mirrors <tt>SpecArgBuilder::help</tt>
      # (<tt>src/spec/builder.rs:594-597</tt>).

      ##
      # :method: help_long
      # :call-seq: help_long(text)
      #
      # Set long help text. Mirrors <tt>SpecArgBuilder::help_long</tt>
      # (<tt>src/spec/builder.rs:600-603</tt>).

      ##
      # :method: help_md
      # :call-seq: help_md(text)
      #
      # Set markdown help text. Mirrors
      # <tt>SpecArgBuilder::help_md</tt>
      # (<tt>src/spec/builder.rs:606-609</tt>).

      ##
      # :method: note
      # :call-seq: note(text)
      #
      # Add a semantic note rendered in help and generated
      # documentation. Mirrors <tt>SpecArgBuilder::note</tt>
      # (<tt>src/spec/builder.rs:612-615</tt>).

      ##
      # :method: warning
      # :call-seq: warning(text)
      #
      # Add a semantic warning rendered in help and generated
      # documentation. Mirrors <tt>SpecArgBuilder::warning</tt>
      # (<tt>src/spec/builder.rs:618-621</tt>).

      ##
      # :method: var
      # :call-seq: var(is_var)
      #
      # Set as variadic (accepts multiple values). Mirrors
      # <tt>SpecArgBuilder::var</tt>
      # (<tt>src/spec/builder.rs:624-627</tt>).

      ##
      # :method: var_min
      # :call-seq: var_min(min)
      #
      # Set minimum count for variadic argument. Mirrors
      # <tt>SpecArgBuilder::var_min</tt>
      # (<tt>src/spec/builder.rs:630-633</tt>).

      ##
      # :method: var_max
      # :call-seq: var_max(max)
      #
      # Set maximum count for variadic argument. Mirrors
      # <tt>SpecArgBuilder::var_max</tt>
      # (<tt>src/spec/builder.rs:636-639</tt>).

      ##
      # :method: required
      # :call-seq: required(is_required)
      #
      # Set as required. Mirrors <tt>SpecArgBuilder::required</tt>
      # (<tt>src/spec/builder.rs:642-645</tt>).

      ##
      # :method: requires
      # :call-seq: requires(selectors)
      #
      # Add arguments that must be satisfied when this positional is
      # present. Mirrors <tt>SpecArgBuilder::requires</tt>
      # (<tt>src/spec/builder.rs:648-657</tt>).

      ##
      # :method: required_if_any
      # :call-seq: required_if_any(selectors)
      #
      # Add selectors whose presence makes this positional required.
      # Mirrors <tt>SpecArgBuilder::required_if_any</tt>
      # (<tt>src/spec/builder.rs:660-669</tt>).

      ##
      # :method: required_if_eq
      # :call-seq: required_if_eq(selector, value)
      #
      # Add a selector/value condition that makes this positional
      # required. Mirrors <tt>SpecArgBuilder::required_if_eq</tt>
      # (<tt>src/spec/builder.rs:672-678</tt>).

      ##
      # :method: required_if_eq_all
      # :call-seq: required_if_eq_all(conditions)
      #
      # Set selector/value conditions which must all match to require
      # this positional. Mirrors
      # <tt>SpecArgBuilder::required_if_eq_all</tt>
      # (<tt>src/spec/builder.rs:681-698</tt>).

      ##
      # :method: required_unless_any
      # :call-seq: required_unless_any(selectors)
      #
      # Add selectors where any presence waives this positional's
      # requirement. Mirrors
      # <tt>SpecArgBuilder::required_unless_any</tt>
      # (<tt>src/spec/builder.rs:701-710</tt>).

      ##
      # :method: required_unless_all
      # :call-seq: required_unless_all(selectors)
      #
      # Add selectors which must all be present to waive this
      # positional's requirement. Mirrors
      # <tt>SpecArgBuilder::required_unless_all</tt>
      # (<tt>src/spec/builder.rs:713-722</tt>).

      ##
      # :method: hide
      # :call-seq: hide(is_hidden)
      #
      # Set as hidden. Mirrors <tt>SpecArgBuilder::hide</tt>
      # (<tt>src/spec/builder.rs:725-728</tt>).

      ##
      # :method: help_heading
      # :call-seq: help_heading(help_heading)
      #
      # Set environment variable name Heading to list this under in
      # help output. Mirrors <tt>SpecArgBuilder::help_heading</tt>
      # (<tt>src/spec/builder.rs:732-735</tt>).

      ##
      # :method: env
      # :call-seq: env(env)
      #
      # Sets +env+. Mirrors <tt>SpecArgBuilder::env</tt>
      # (<tt>src/spec/builder.rs:737-740</tt>).

      ##
      # :method: env_fallback
      # :call-seq: env_fallback(env)
      #
      # Add an environment fallback, consulted after the canonical
      # variable. Mirrors <tt>SpecArgBuilder::env_fallback</tt>
      # (<tt>src/spec/builder.rs:743-746</tt>).

      ##
      # :method: deprecated_env
      # :call-seq: deprecated_env(env)
      #
      # Add a deprecated environment alias, consulted after ordinary
      # fallbacks. Mirrors <tt>SpecArgBuilder::deprecated_env</tt>
      # (<tt>src/spec/builder.rs:749-752</tt>).

      ##
      # :method: double_dash
      # :call-seq: double_dash(behavior)
      #
      # Set the double-dash behavior. Mirrors
      # <tt>SpecArgBuilder::double_dash</tt>
      # (<tt>src/spec/builder.rs:755-758</tt>).

      ##
      # :method: choices
      # :call-seq: choices(choices)
      #
      # Set choices for this argument. Mirrors
      # <tt>SpecArgBuilder::choices</tt>
      # (<tt>src/spec/builder.rs:761-773</tt>).

      ##
      # :method: validate
      # :call-seq: validate(expression)
      #
      # Set a portable expr expression that must accept each raw
      # value. Mirrors <tt>SpecArgBuilder::validate</tt>
      # (<tt>src/spec/builder.rs:776-779</tt>).

      ##
      # :method: validate_error
      # :call-seq: validate_error(message)
      #
      # Set the message reported when validation returns false.
      # Mirrors <tt>SpecArgBuilder::validate_error</tt>
      # (<tt>src/spec/builder.rs:782-785</tt>).

      ##
      # :method: choices_run
      # :call-seq: choices_run(run)
      #
      # Take further choices from the lines a shell command prints
      # (<tt>choices run=</tt>).  The command runs when a value is
      # checked, a word is completed, or a running program shows its
      # help; generated docs and code describe it without running it.
      # Mirrors <tt>SpecArgBuilder::choices_run</tt>
      # (<tt>src/spec/builder.rs:791-795</tt>).

      ##
      # :method: choices_env
      # :call-seq: choices_env(env)
      #
      # Set choices from an environment variable. Mirrors
      # <tt>SpecArgBuilder::choices_env</tt>
      # (<tt>src/spec/builder.rs:799-803</tt>). Defined only when the
      # gem is built with usage-lib's +unstable_choices_env+ feature
      # (FEATURES).

      ##
      # :method: usage
      # :call-seq: usage(usage)
      #
      # Set the rendered usage string. <tt>build</tt> derives this
      # when unset. Mirrors <tt>SpecArgBuilder::usage</tt>
      # (<tt>src/spec/builder.rs:806-809</tt>).

      ##
      # :method: help_first_line
      # :call-seq: help_first_line(text)
      #
      # Set the first line of help text. Derived from <tt>help</tt>
      # when unset. Mirrors <tt>SpecArgBuilder::help_first_line</tt>
      # (<tt>src/spec/builder.rs:812-815</tt>).

      ##
      # :method: effect
      # :call-seq: effect(effect)
      #
      # Raise the command's effect when this argument is supplied.
      # Mirrors <tt>SpecArgBuilder::effect</tt>
      # (<tt>src/spec/builder.rs:818-821</tt>).

      ##
      # :method: complete
      # :call-seq: complete(complete)
      #
      # Attach a completer to this argument itself, the builder form
      # of a <tt>complete</tt> node written inside <tt>arg</tt>. It
      # wins over a <tt>complete</tt> found by name. <tt>build</tt>
      # sets the completer's name to the argument's, lowercased,
      # replacing any name it was given. Mirrors
      # <tt>SpecArgBuilder::complete</tt>
      # (<tt>src/spec/builder.rs:826-829</tt>).
    end

    class SpecArg
      ##
      # :singleton-method: builder
      # A new #SpecArgBuilder. Mirrors <tt>SpecArg::builder</tt>.
    end

    # A builder of a command, a #SpecCommand. Each method sets what it names and
    # answers the builder, so calls chain as Rust's do; #build answers the
    # SpecCommand and uses the builder up, after which any call raises
    # +IOError+, since Rust's +build+ takes the builder. +dup+ copies an
    # unused builder, as Rust's +Clone+ does. A frozen builder raises
    # +FrozenError+ and is shareable between Ractors; an unfrozen one reaches
    # another Ractor as a copy. SpecCommand.builder answers a new one too. Mirrors
    # usage's
    # +SpecCommandBuilder+ (<tt>src/spec/builder.rs:854-1157</tt>; plan 026,
    # decision 4).
    #
    # === Example
    #
    #   cmd = Ferro::Usage::SpecCommandBuilder.new.name("install").aliases(%w[i add]).build
    #   cmd.aliases # => ["i", "add"]
    class SpecCommandBuilder
      include Model::Owned
      private_class_method :allocate

      ##
      # :singleton-method: new
      # A builder with nothing set. Mirrors <tt>SpecCommandBuilder::new</tt>.

      # usage's derived +Default+ for the builder, which +new+ answers too.
      # Mirrors <tt>SpecCommandBuilder::default</tt>.
      def self.default
        new
      end

      ##
      # :method: build
      # The #SpecCommand built, the caller's own, with what usage derives at
      # the end (its usage line, and a name from its first long or short
      # spelling where none was set). Uses the builder up. Mirrors
      # <tt>SpecCommandBuilder::build</tt>.

      ##
      # :method: debug
      # usage's derived +Debug+ text for the builder, formatted by Rust.

      ##
      # :method: surface
      # :call-seq: surface(surface)
      #
      # Label the audience or compatibility surface this command
      # belongs to. Mirrors <tt>SpecCommandBuilder::surface</tt>
      # (<tt>src/spec/builder.rs:861-864</tt>).

      ##
      # :method: available_if
      # :call-seq: available_if(condition)
      #
      # Add a descriptive availability condition. Mirrors
      # <tt>SpecCommandBuilder::available_if</tt>
      # (<tt>src/spec/builder.rs:867-870</tt>).

      ##
      # :method: name
      # :call-seq: name(name)
      #
      # Set the command name. Mirrors
      # <tt>SpecCommandBuilder::name</tt>
      # (<tt>src/spec/builder.rs:877-880</tt>).

      ##
      # :method: alias
      # :call-seq: alias(alias)
      #
      # Add an alias (can be called multiple times). Mirrors
      # <tt>SpecCommandBuilder::alias</tt>
      # (<tt>src/spec/builder.rs:883-886</tt>). Call it with a
      # receiver, as Ruby requires for a name that is a keyword.

      ##
      # :method: aliases
      # :call-seq: aliases(aliases)
      #
      # Add multiple aliases at once. Mirrors
      # <tt>SpecCommandBuilder::aliases</tt>
      # (<tt>src/spec/builder.rs:889-898</tt>).

      ##
      # :method: hidden_alias
      # :call-seq: hidden_alias(alias)
      #
      # Add a hidden alias (can be called multiple times). Mirrors
      # <tt>SpecCommandBuilder::hidden_alias</tt>
      # (<tt>src/spec/builder.rs:901-904</tt>).

      ##
      # :method: hidden_aliases
      # :call-seq: hidden_aliases(aliases)
      #
      # Add multiple hidden aliases at once. Mirrors
      # <tt>SpecCommandBuilder::hidden_aliases</tt>
      # (<tt>src/spec/builder.rs:907-916</tt>).

      ##
      # :method: flag
      # :call-seq: flag(flag)
      #
      # Add a flag to the command. Mirrors
      # <tt>SpecCommandBuilder::flag</tt>
      # (<tt>src/spec/builder.rs:919-922</tt>).

      ##
      # :method: flags
      # :call-seq: flags(flags)
      #
      # Add multiple flags at once. Mirrors
      # <tt>SpecCommandBuilder::flags</tt>
      # (<tt>src/spec/builder.rs:925-928</tt>).

      ##
      # :method: arg
      # :call-seq: arg(arg)
      #
      # Add an argument to the command. Mirrors
      # <tt>SpecCommandBuilder::arg</tt>
      # (<tt>src/spec/builder.rs:931-934</tt>).

      ##
      # :method: args
      # :call-seq: args(args)
      #
      # Add multiple arguments at once. Mirrors
      # <tt>SpecCommandBuilder::args</tt>
      # (<tt>src/spec/builder.rs:937-940</tt>).

      ##
      # :method: help
      # :call-seq: help(text)
      #
      # Set help text. Mirrors <tt>SpecCommandBuilder::help</tt>
      # (<tt>src/spec/builder.rs:943-946</tt>).

      ##
      # :method: help_long
      # :call-seq: help_long(text)
      #
      # Set long help text. Mirrors
      # <tt>SpecCommandBuilder::help_long</tt>
      # (<tt>src/spec/builder.rs:949-952</tt>).

      ##
      # :method: help_md
      # :call-seq: help_md(text)
      #
      # Set markdown help text. Mirrors
      # <tt>SpecCommandBuilder::help_md</tt>
      # (<tt>src/spec/builder.rs:955-958</tt>).

      ##
      # :method: hide
      # :call-seq: hide(is_hidden)
      #
      # Set as hidden. Mirrors <tt>SpecCommandBuilder::hide</tt>
      # (<tt>src/spec/builder.rs:961-964</tt>).

      ##
      # :method: subcommand_required
      # :call-seq: subcommand_required(required)
      #
      # Set subcommand required. Mirrors
      # <tt>SpecCommandBuilder::subcommand_required</tt>
      # (<tt>src/spec/builder.rs:967-970</tt>).

      ##
      # :method: subcommand_help_heading
      # :call-seq: subcommand_help_heading(heading)
      #
      # Set the heading for this command's subcommand list. Mirrors
      # <tt>SpecCommandBuilder::subcommand_help_heading</tt>
      # (<tt>src/spec/builder.rs:973-976</tt>).

      ##
      # :method: subcommand_value_name
      # :call-seq: subcommand_value_name(name)
      #
      # Set the synopsis placeholder for a subcommand. Mirrors
      # <tt>SpecCommandBuilder::subcommand_value_name</tt>
      # (<tt>src/spec/builder.rs:979-982</tt>).

      ##
      # :method: term_width
      # :call-seq: term_width(width)
      #
      # Set a fixed help width. Zero disables wrapping. Mirrors
      # <tt>SpecCommandBuilder::term_width</tt>
      # (<tt>src/spec/builder.rs:985-988</tt>).

      ##
      # :method: max_term_width
      # :call-seq: max_term_width(width)
      #
      # Cap detected terminal width when no fixed width is set. Zero
      # disables the cap. Mirrors
      # <tt>SpecCommandBuilder::max_term_width</tt>
      # (<tt>src/spec/builder.rs:991-994</tt>).

      ##
      # :method: external_subcommand
      # :call-seq: external_subcommand(enabled)
      #
      # Forward an unmatched word as an external command plus the rest
      # of argv. Mirrors
      # <tt>SpecCommandBuilder::external_subcommand</tt>
      # (<tt>src/spec/builder.rs:997-1000</tt>).

      ##
      # :method: disable_help_flag
      # :call-seq: disable_help_flag(disabled)
      #
      # Enable or disable the synthesized <tt>--help</tt> and
      # <tt>-h</tt> flags. Mirrors
      # <tt>SpecCommandBuilder::disable_help_flag</tt>
      # (<tt>src/spec/builder.rs:1003-1006</tt>).

      ##
      # :method: disable_help_subcommand
      # :call-seq: disable_help_subcommand(disabled)
      #
      # Enable or disable the synthesized <tt>help</tt> subcommand
      # route. Mirrors
      # <tt>SpecCommandBuilder::disable_help_subcommand</tt>
      # (<tt>src/spec/builder.rs:1009-1012</tt>).

      ##
      # :method: disable_version_flag
      # :call-seq: disable_version_flag(disabled)
      #
      # Enable or disable the synthesized <tt>--version</tt> and
      # <tt>-V</tt> flags. Mirrors
      # <tt>SpecCommandBuilder::disable_version_flag</tt>
      # (<tt>src/spec/builder.rs:1015-1018</tt>).

      ##
      # :method: args_override_self
      # :call-seq: args_override_self(enabled)
      #
      # Set whether a later scalar flag occurrence replaces an earlier
      # one.  Enabled by default. Set false to reject duplicate scalar
      # flags. Mirrors <tt>SpecCommandBuilder::args_override_self</tt>
      # (<tt>src/spec/builder.rs:1023-1026</tt>).

      ##
      # :method: subcommand_negates_reqs
      # :call-seq: subcommand_negates_reqs(enabled)
      #
      # Set whether selecting a subcommand suppresses this command's
      # requirements. Mirrors
      # <tt>SpecCommandBuilder::subcommand_negates_reqs</tt>
      # (<tt>src/spec/builder.rs:1029-1032</tt>).

      ##
      # :method: args_conflicts_with_subcommands
      # :call-seq: args_conflicts_with_subcommands(enabled)
      #
      # Set whether arguments on this command exclude a later
      # subcommand. Mirrors
      # <tt>SpecCommandBuilder::args_conflicts_with_subcommands</tt>
      # (<tt>src/spec/builder.rs:1035-1038</tt>).

      ##
      # :method: subcommand_precedence_over_arg
      # :call-seq: subcommand_precedence_over_arg(enabled)
      #
      # Sets +subcommand_precedence_over_arg+. Mirrors
      # <tt>SpecCommandBuilder::subcommand_precedence_over_arg</tt>
      # (<tt>src/spec/builder.rs:1040-1043</tt>).

      ##
      # :method: allow_missing_positional
      # :call-seq: allow_missing_positional(enabled)
      #
      # Sets +allow_missing_positional+. Mirrors
      # <tt>SpecCommandBuilder::allow_missing_positional</tt>
      # (<tt>src/spec/builder.rs:1045-1048</tt>).

      ##
      # :method: effect
      # :call-seq: effect(effect)
      #
      # Set what running this command does to the world. Mirrors
      # <tt>SpecCommandBuilder::effect</tt>
      # (<tt>src/spec/builder.rs:1051-1054</tt>).

      ##
      # :method: deprecated
      # :call-seq: deprecated(msg)
      #
      # Set deprecated message. Mirrors
      # <tt>SpecCommandBuilder::deprecated</tt>
      # (<tt>src/spec/builder.rs:1057-1060</tt>).

      ##
      # :method: deprecated_warn_at
      # :call-seq: deprecated_warn_at(version)
      #
      # Sets +deprecated_warn_at+. Mirrors
      # <tt>SpecCommandBuilder::deprecated_warn_at</tt>
      # (<tt>src/spec/builder.rs:1062-1065</tt>).

      ##
      # :method: deprecated_remove_at
      # :call-seq: deprecated_remove_at(version)
      #
      # Sets +deprecated_remove_at+. Mirrors
      # <tt>SpecCommandBuilder::deprecated_remove_at</tt>
      # (<tt>src/spec/builder.rs:1067-1070</tt>).

      ##
      # :method: restart_token
      # :call-seq: restart_token(token)
      #
      # Set restart token for resetting argument parsing e.g.,
      # <tt>mise run lint ::: test ::: check</tt> with
      # restart_token=":::". Mirrors
      # <tt>SpecCommandBuilder::restart_token</tt>
      # (<tt>src/spec/builder.rs:1074-1077</tt>).

      ##
      # :method: subcommand
      # :call-seq: subcommand(cmd)
      #
      # Add a subcommand (can be called multiple times). Mirrors
      # <tt>SpecCommandBuilder::subcommand</tt>
      # (<tt>src/spec/builder.rs:1080-1083</tt>).

      ##
      # :method: subcommands
      # :call-seq: subcommands(cmds)
      #
      # Add multiple subcommands at once. Mirrors
      # <tt>SpecCommandBuilder::subcommands</tt>
      # (<tt>src/spec/builder.rs:1086-1091</tt>).

      ##
      # :method: before_help
      # :call-seq: before_help(text)
      #
      # Set before_help text (displayed before the help message).
      # Mirrors <tt>SpecCommandBuilder::before_help</tt>
      # (<tt>src/spec/builder.rs:1094-1097</tt>).

      ##
      # :method: before_help_long
      # :call-seq: before_help_long(text)
      #
      # Set before_help_long text. Mirrors
      # <tt>SpecCommandBuilder::before_help_long</tt>
      # (<tt>src/spec/builder.rs:1100-1103</tt>).

      ##
      # :method: before_help_md
      # :call-seq: before_help_md(text)
      #
      # Set before_help markdown text. Mirrors
      # <tt>SpecCommandBuilder::before_help_md</tt>
      # (<tt>src/spec/builder.rs:1106-1109</tt>).

      ##
      # :method: after_help
      # :call-seq: after_help(text)
      #
      # Set after_help text (displayed after the help message).
      # Mirrors <tt>SpecCommandBuilder::after_help</tt>
      # (<tt>src/spec/builder.rs:1112-1115</tt>).

      ##
      # :method: after_help_long
      # :call-seq: after_help_long(text)
      #
      # Set after_help_long text. Mirrors
      # <tt>SpecCommandBuilder::after_help_long</tt>
      # (<tt>src/spec/builder.rs:1118-1121</tt>).

      ##
      # :method: after_help_md
      # :call-seq: after_help_md(text)
      #
      # Set after_help markdown text. Mirrors
      # <tt>SpecCommandBuilder::after_help_md</tt>
      # (<tt>src/spec/builder.rs:1124-1127</tt>).

      ##
      # :method: example
      # :call-seq: example(code)
      #
      # Add an example (can be called multiple times). Mirrors
      # <tt>SpecCommandBuilder::example</tt>
      # (<tt>src/spec/builder.rs:1130-1133</tt>).

      ##
      # :method: example_with_help
      # :call-seq: example_with_help(code, header, help)
      #
      # Add an example with header and help text. Mirrors
      # <tt>SpecCommandBuilder::example_with_help</tt>
      # (<tt>src/spec/builder.rs:1136-1147</tt>).
    end

    class SpecCommand
      ##
      # :singleton-method: builder
      # A new #SpecCommandBuilder. Mirrors <tt>SpecCommand::builder</tt>.
    end

    class Spec
      # Rust's module <tt>usage::spec::builder</tt>.
      module Builder
        # The same class as Ferro::Usage::SpecFlagBuilder.
        SpecFlagBuilder = Usage::SpecFlagBuilder
        # The same class as Ferro::Usage::SpecArgBuilder.
        SpecArgBuilder = Usage::SpecArgBuilder
        # The same class as Ferro::Usage::SpecCommandBuilder.
        SpecCommandBuilder = Usage::SpecCommandBuilder
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
