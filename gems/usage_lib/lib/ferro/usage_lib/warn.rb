# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT
#++

module Ferro
  module UsageLib
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: MIT
    # SPDX-SnippetCopyrightText: 2025 Jeff Dickey
    # SPDX-SnippetComment: the warn module of usage-lib 7.5.0, src/warn.rs:1-177
    #++

    class Warning < Data.define(:kind, :name, :message, :warn_at, :remove_at, :replacement)
      include Model::HashByIdentity

      def self.flag(name, message, warn_at, remove_at)
        made = Native.warning_new(:flag, Arguments.string(name), message, warn_at, remove_at)
        new(made.kind, made.name, made.message, made.warn_at, made.remove_at, made.replacement)
      end

      def self.command(name, message, warn_at, remove_at)
        made = Native.warning_new(:command, Arguments.string(name), message, warn_at, remove_at)
        new(made.kind, made.name, made.message, made.warn_at, made.remove_at, made.replacement)
      end

      def self.env(name, replacement)
        made = Native.warning_new(:env, Arguments.string(name), replacement, nil, nil)
        new(made.kind, made.name, made.message, made.warn_at, made.remove_at, made.replacement)
      end

      def render
        Native.warning_text(native_members, false)
      end

      def debug
        Native.warning_text(native_members, true)
      end

      private def native_members
        [kind.name, name, message, warn_at, remove_at, replacement]
      end
    end

    class WarningKind
      extend Model::FieldlessEnum
      include Model::Variant

      variants :DeprecatedFlag, :DeprecatedCommand, :DeprecatedEnv, :Other

      def self.default
        Native.warning_kind_default
      end

      def debug
        name
      end
    end

    module Warn
      Warning = UsageLib::Warning

      WarningKind = UsageLib::WarningKind

      def self.version_reaches(current, warn_at)
        Native.version_reaches(current && Arguments.string(current), warn_at && Arguments.string(warn_at))
      end

      def self.compare(a, b)
        Native.version_compare(Arguments.string(a), Arguments.string(b))
      end

      def self.retain_reached(warnings, version)
        warnings.select! { |warning| version_reaches(version, warning.warn_at) }
        nil
      end

      def self.render(warnings)
        Native.warnings_render(Array(warnings).map { |warning| warning.__send__(:native_members) })
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
