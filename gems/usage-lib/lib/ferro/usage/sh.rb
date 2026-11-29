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
    # SPDX-SnippetComment: usage-lib 7.4.1's sh, src/sh.rs:1-158
    #++

    # Running the shell scripts a spec embeds in <tt>run=</tt>, as usage
    # runs a <tt>choices run=</tt> or a +mount+: Rust's module
    # <tt>usage::sh</tt>.
    #
    # usage hands the script to <tt>sh -c</tt>, the language a spec's
    # <tt>run=</tt> is written in. On Windows, when no +sh+ can be started,
    # it falls back to <tt>cmd /c</tt>, which runs a plain command but no
    # pipeline, <tt>a; b</tt>, or shebang script. Standard input is closed
    # and standard error is the process's own, and the script sees
    # +__USAGE+ set to usage's version, 7.4.1.
    #
    # Both methods release Ruby's global VM lock while the script runs, so
    # other threads run meanwhile. Neither can be interrupted: usage waits
    # for the script as Rust's +Command::output+ does, so Ctrl-C,
    # <tt>Timeout.timeout</tt>, and <tt>Thread#kill</tt> act when the script
    # has ended.
    #
    # === Example
    #
    #   Ferro::Usage::Sh.sh("echo hello") # => "hello\n"
    module Sh
      # What the script printed to standard output. Raises
      # Error::UsageErr::ShellError when no shell starts, the script exits
      # with a status other than 0 or is ended by a signal, or its output
      # is not valid UTF-8. Mirrors <tt>sh::sh</tt> (<tt>src/sh.rs:69-87</tt>).
      #
      # [script] String.
      def self.sh(script)
        Arguments.settle(Native.sh_with_env(Arguments.string(script), nil))
      end

      # As Sh.sh, with +env+'s variables added to the process environment
      # the script inherits, not put in its place: a Hash without +PATH+
      # still leaves the script its +PATH+. +nil+ adds none. Mirrors
      # <tt>sh::sh_with_env</tt> (<tt>src/sh.rs:89-130</tt>).
      #
      # [script] String.
      # [env] Hash of String to String, or +nil+.
      def self.sh_with_env(script, env)
        Arguments.settle(Native.sh_with_env(Arguments.string(script), env && Arguments.env(env)))
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
