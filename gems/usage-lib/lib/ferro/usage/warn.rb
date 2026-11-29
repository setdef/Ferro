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
    # SPDX-SnippetComment: the warn module of usage-lib 7.4.1, src/warn.rs:1-177
    #++

    # One thing a command line used that its spec says not to use any more:
    # a deprecated flag, command, or environment variable. ParseOutput#warnings
    # lists them; nothing prints them, so a program renders them when its
    # logging is ready.
    #
    # Mirrors usage's +Warning+ (<tt>src/warn.rs:13-110</tt>).
    #
    # === Example
    #
    #   warning = Ferro::Usage::Warning.flag("--old", nil, nil, "2.0")
    #   warning.render # => "warning: --old is deprecated, removed at 2.0\n"
    class Warning < Data.define(:kind, :name, :message, :warn_at, :remove_at, :replacement)
      # A deprecated flag that was given, named as the user names it.
      # Mirrors <tt>Warning::flag</tt>.
      #
      # [name] String.
      # [message] String, or +nil+.
      # [warn_at] String, or +nil+.
      # [remove_at] String, or +nil+.
      def self.flag(name, message, warn_at, remove_at)
        Native.warning_new(:flag, Arguments.string(name), message, warn_at, remove_at)
      end

      # A deprecated command that was chosen. Mirrors <tt>Warning::command</tt>.
      #
      # [name] String.
      # [message] String, or +nil+.
      # [warn_at] String, or +nil+.
      # [remove_at] String, or +nil+.
      def self.command(name, message, warn_at, remove_at)
        Native.warning_new(:command, Arguments.string(name), message, warn_at, remove_at)
      end

      # A value read from a deprecated environment alias, and its current
      # name. Mirrors <tt>Warning::env</tt>.
      #
      # [name] String.
      # [replacement] String, or +nil+.
      def self.env(name, replacement)
        Native.warning_new(:env, Arguments.string(name), replacement, nil, nil)
      end

      # What to print for the warning, one line. Mirrors
      # <tt>Warning::render</tt> (<tt>src/warn.rs:95-110</tt>).
      def render
        Native.warning_text(native_members, false)
      end

      # usage's derived +Debug+ text, formatted by Rust.
      def debug
        Native.warning_text(native_members, true)
      end

      # The members, for the native layer.
      private def native_members
        [kind.name, name, message, warn_at, remove_at, replacement]
      end
    end

    # The kinds of deprecation a parse can meet: DeprecatedFlag,
    # DeprecatedCommand, DeprecatedEnv, and Other, the default. Mirrors
    # usage's +WarningKind+ (<tt>src/warn.rs:30-45</tt>), whose
    # <tt>#[non_exhaustive]</tt> makes a later kind read as Other here.
    class WarningKind
      extend Model::FieldlessEnum
      include Model::Variant

      variants :DeprecatedFlag, :DeprecatedCommand, :DeprecatedEnv, :Other

      # The default, Other. Mirrors the derived +Default+.
      def self.default
        Native.warning_kind_default
      end

      # usage's derived +Debug+ text: the variant's name.
      def debug
        name
      end
    end

    # Rust's module <tt>usage::warn</tt>.
    module Warn
      # The same class as Ferro::Usage::Warning.
      Warning = Usage::Warning

      # The same class as Ferro::Usage::WarningKind.
      WarningKind = Usage::WarningKind

      # Whether a program at version +current+ has reached +warn_at+, the
      # release a deprecation starts warning at; +true+ when either is
      # +nil+ or unreadable. Mirrors <tt>warn::version_reaches</tt>
      # (<tt>src/warn.rs:112-125</tt>).
      #
      # [current] String, or +nil+.
      # [warn_at] String, or +nil+.
      def self.version_reaches(current, warn_at)
        Native.version_reaches(current && Arguments.string(current), warn_at && Arguments.string(warn_at))
      end

      # Orders two versions: -1, 0, or 1, or +nil+ when either is not a
      # version usage reads. Mirrors <tt>warn::compare</tt>
      # (<tt>src/warn.rs:127-151</tt>), whose +Ordering+ is Ruby's
      # <tt><=></tt> answer.
      #
      # [a] String.
      # [b] String.
      def self.compare(a, b)
        Native.version_compare(Arguments.string(a), Arguments.string(b))
      end

      # Removes from +warnings+, in place, those a program at +version+
      # has not reached, as Rust's <tt>&mut Vec</tt> is changed, and
      # returns +nil+, as the function returns <tt>()</tt>. Mirrors
      # <tt>warn::retain_reached</tt> (<tt>src/warn.rs:168-172</tt>).
      #
      # [warnings] Array of Warning.
      # [version] String, or +nil+.
      def self.retain_reached(warnings, version)
        warnings.select! { |warning| version_reaches(version, warning.warn_at) }
        nil
      end

      # Every warning, one line each, in order. Mirrors <tt>warn::render</tt>
      # (<tt>src/warn.rs:174-177</tt>).
      #
      # [warnings] Array of Warning.
      def self.render(warnings)
        Native.warnings_render(Array(warnings).map { |warning| warning.__send__(:native_members) })
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
