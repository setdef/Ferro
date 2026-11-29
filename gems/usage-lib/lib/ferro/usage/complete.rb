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
    # SPDX-SnippetComment: usage-lib 7.4.1's complete, src/complete/mod.rs:1-90
    #++

    # Shell completion scripts: Rust's module <tt>usage::complete</tt>,
    # which the usage CLI's <tt>usage generate completion</tt> runs.
    #
    # A script asks the +usage+ binary for its completions as the user
    # types, from a spec it embeds or one it gets by running a command.
    #
    # === Example
    #
    #   options = Ferro::Usage::Complete::CompleteOptions.new(
    #     usage_bin: "usage", shell: "bash", bin: "mycli", cache_key: nil,
    #     spec: nil, usage_cmd: "mycli usage", source_file: nil,
    #   )
    #   File.write("mycli.bash", Ferro::Usage::Complete.complete(options))
    module Complete
      # What to generate a completion script for. Mirrors usage's
      # +CompleteOptions+ (<tt>src/complete/mod.rs:10-26</tt>), a struct of
      # public fields, so a +Data+ value.
      #
      # [usage_bin] String: how the script runs +usage+, such as
      #   <tt>"usage"</tt> or <tt>"/usr/local/bin/usage"</tt>.
      # [shell] String: <tt>"bash"</tt>, <tt>"fish"</tt>, <tt>"nu"</tt>,
      #   <tt>"powershell"</tt>, or <tt>"zsh"</tt>.
      # [bin] String: the name of the program being completed.
      # [cache_key] String, such as the program's version, or +nil+: when
      #   it is the same, the script reuses the spec it fetched before.
      # [spec] Spec to embed in the script, or +nil+. It holds a frozen
      #   copy of the spec given, as Rust's field owns its spec: a later
      #   change to that spec does not reach it.
      # [usage_cmd] String, the command that prints the spec, or +nil+.
      # [source_file] String for the script's <tt>@generated</tt>
      #   comment, or +nil+.
      class CompleteOptions < Data.define(:usage_bin, :shell, :bin, :cache_key, :spec, :usage_cmd, :source_file)
        ##
        # Keeps the members, and a frozen copy of +spec+.
        def initialize(**members)
          # @type method initialize: (**(String | Spec | nil)) -> void
          spec = members[:spec]
          Data.instance_method(:initialize).bind_call(self, **members, spec: spec&.dup&.freeze)
        end
      end

      # The completion script +options+ describe. A spec that declares a
      # view for <tt>options.bin</tt> is completed as that view. Raises
      # Error::UsageErr::UnsupportedShell for a shell usage has no script
      # for, and Error::UsageErr::InvalidView for a view it cannot make.
      # Mirrors <tt>complete::complete</tt> (<tt>src/complete/mod.rs:28-71</tt>).
      #
      # [options] CompleteOptions.
      def self.complete(options)
        raise TypeError, "wrong argument type #{options.class} (expected #{CompleteOptions})" unless
          options.is_a?(CompleteOptions)

        members = [
          Arguments.string(options.usage_bin),
          Arguments.string(options.shell),
          Arguments.string(options.bin),
          options.cache_key && Arguments.string(options.cache_key),
          options.spec,
          options.usage_cmd && Arguments.string(options.usage_cmd),
          options.source_file && Arguments.string(options.source_file),
        ]
        Arguments.settle(Native.complete(_ = members))
      end

      # The script, for +shell+, that completes every program on +PATH+
      # whose first line is a +usage+ shebang, with no script of its own;
      # the user sources it once from the shell's startup file. +usage_bin+
      # is how it runs +usage+. Raises Error::UsageErr::UnsupportedShell
      # for a shell other than <tt>"bash"</tt>, <tt>"fish"</tt>, or
      # <tt>"zsh"</tt>. Mirrors <tt>complete::complete_init</tt>
      # (<tt>src/complete/mod.rs:73-90</tt>).
      #
      # [shell] String.
      # [usage_bin] String.
      def self.complete_init(shell, usage_bin)
        Arguments.settle(Native.complete_init(Arguments.string(shell), Arguments.string(usage_bin)))
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
