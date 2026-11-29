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
    # SPDX-SnippetComment: usage-lib 7.4.1's help_template, src/help_template.rs:1-305
    #++

    # The named sections a spec's +help_template+ may place, and how one is
    # filled in: Rust's module <tt>usage::help_template</tt>.
    #
    # A spec can say what order its help sections come in,
    # <tt>help_template "{{about}}{{usage}}..."</tt>, and nothing more. The
    # template holds placeholders for pre-rendered sections, from the
    # closed list SECTIONS, and colour tags, <tt>{$heading}...{/$}</tt>,
    # from STYLES.
    #
    # Where usage answers Rust's <tt>Result<(), String></tt>, as HelpTemplate.check
    # does, Ruby raises +RuntimeError+ with usage's message, as
    # <tt>raise "message"</tt> does, since usage gives the error no type.
    #
    # === Example
    #
    #   Ferro::Usage::HelpTemplate.check("{{usage}}\n\n{{flags}}") # => nil
    #   Ferro::Usage::HelpTemplate.substitute("[{{usage}}]") { |name| "Usage: ex" if name == "usage" }
    #   # => "[Usage: ex]"
    module HelpTemplate
      # The sections a template may name, and nothing else: +about+,
      # +usage+, +commands+, +args+, +flags+, +grouped_args+,
      # +ungrouped_args+, +grouped_flags+, +ungrouped_flags+, and
      # +after_help+. A frozen Array of frozen Strings. Mirrors
      # <tt>help_template::SECTIONS</tt> (<tt>src/help_template.rs:12-37</tt>).
      SECTIONS = Native.help_template_sections

      # The styles a template may apply to its own text or to a rendered
      # section, such as +heading+, +cyan+, and +bold+, combined with
      # <tt>+</tt>. A frozen Array of frozen Strings. Mirrors
      # <tt>help_template::STYLES</tt> (<tt>src/help_template.rs:39-65</tt>).
      STYLES = Native.help_template_styles

      # Whether +template+ is one an author wrote, rather than an empty or
      # whitespace-only String, which renders as the default page. Mirrors
      # <tt>help_template::is_set</tt> (<tt>src/help_template.rs:170-178</tt>).
      #
      # [template] String.
      def self.is_set(template)
        Native.help_template_is_set(Arguments.string(template))
      end

      # +nil+ if every <tt>{{...}}</tt> in +template+ names a section and
      # every colour tag a style; else raises +RuntimeError+ with usage's
      # message, which names the sections. usage holds a spec's template to
      # this check when it reads the spec. Mirrors
      # <tt>help_template::check</tt> (<tt>src/help_template.rs:180-209</tt>).
      #
      # [template] String.
      def self.check(template)
        message = Native.help_template_check(Arguments.string(template))
        raise message if message
      end

      # +template+, filled in: each placeholder that names a section
      # becomes what +section+ answers for that name, a String, or stays as
      # it was written when +section+ answers +nil+. Colour tags are
      # removed, and each run of blank lines left behind by an empty
      # section becomes one, so one template serves commands that lack a
      # section. Mirrors <tt>help_template::substitute</tt>
      # (<tt>src/help_template.rs:211-221</tt>).
      #
      # +section+ is Rust's closure: a block, or a callable given in its
      # place, not both. It runs during the substitution, with the GVL
      # held. An exception it raises stops the substitution, which asks no
      # further section, and propagates. An answer other than a String or
      # +nil+ raises +TypeError+.
      #
      # [template] String.
      # [section] An object that answers +call+ with a section's name, or
      #   +nil+ when a block is given.
      def self.substitute(template, section = nil, &block)
        Native.help_template_substitute(Arguments.string(template), HelpTemplate.__send__(:callable, section, block))
      end

      # +nil+ if +specification+, styles combined with <tt>+</tt>, names
      # only STYLES; else raises +RuntimeError+ with usage's message. usage
      # checks every style a spec names this way, such as
      # <tt>logo "..." style="cyan+bold"</tt>. Mirrors
      # <tt>help_template::check_style</tt> (<tt>src/help_template.rs:286-305</tt>).
      #
      # [specification] String.
      def self.check_style(specification)
        message = Native.help_template_check_style(Arguments.string(specification))
        raise message if message
      end

      # The callable that answers for each section: +section+ or +block+,
      # exactly one of them.
      private_class_method def self.callable(section, block)
        raise ArgumentError, "give section or a block, not both" if section && block

        answer = _ = section || block
        raise ArgumentError, "give section or a block" if answer.nil?
        raise TypeError, "wrong argument type #{answer.class} (expected a callable)" unless answer.respond_to?(:call)

        answer
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
