# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT
#++

require "ferro/usage/ferro_usage"

module Ferro
  module Usage
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: MIT
    # SPDX-SnippetCopyrightText: 2025 Jeff Dickey
    # SPDX-SnippetComment: Spec and its readers, from usage-lib 7.4.1
    #   src/spec/mod.rs:48-1717
    #++

    # A usage spec: the commands, flags, and arguments of a program, read
    # from the KDL that describes them.
    #
    # A program that describes its command line once, in a spec, can
    # parse its arguments by it (Parser), print its help from it
    # (Docs::Cli.render_help), and have its reference, man page, and
    # completions generated from the same file by the usage CLI. Read one
    # with Spec.from_str or Spec.parse_file; a mistake in it raises an
    # Error::UsageErr, such as Error::UsageErr::KdlError for text that is
    # not KDL.
    #
    # A spec is frozen and shareable between Ractors: usage's +Spec+ is
    # +Send+ and +Sync+, and nothing here changes one (plan 025, decision
    # 4). +dup+ and +clone+ answer the spec itself. #to_s writes it back as
    # KDL.
    #
    # Rust's module <tt>usage::spec</tt> and this class have one Ruby name,
    # so the class also holds that module's items.
    #
    # Mirrors usage's +Spec+ (<tt>src/spec/mod.rs:48-194</tt>).
    #
    # === Example
    #
    #   spec = Ferro::Usage::Spec.from_str(<<~KDL)
    #     bin "mycli"
    #     flag "-v --verbose"
    #     arg "<file>"
    #   KDL
    #   spec.to_s # => "name mycli\nbin mycli\nflag \"-v --verbose\"\narg <file>\n"
    class Spec
      # Reads a spec from KDL +text+. Mirrors <tt>impl FromStr for
      # Spec</tt> (<tt>src/spec/mod.rs:1645-1656</tt>): Rust's
      # <tt>text.parse::<Spec>()</tt>.
      #
      # Raises Error::UsageErr for text that is not a spec.
      #
      # [text] String.
      #
      # === Example
      #
      #   Ferro::Usage::Spec.from_str(%(bin "mycli")).to_s # => "name mycli\nbin mycli\n"
      def self.from_str(text)
        Arguments.settle(Native.spec_from_str(Arguments.string(text)))
      end

      # Reads the spec in the file at +path+, with the files it includes,
      # and runs the command of each +mount+ it declares. A spec with no
      # +bin+ takes the file's name. Mirrors <tt>Spec::parse_file</tt>
      # (<tt>src/spec/mod.rs:262-307</tt>).
      #
      # Raises Error::UsageErr::FileError for a file that cannot be read,
      # and the other Error::UsageErr classes for one that is not a spec.
      #
      # [path] String, or an object that answers +to_path+.
      def self.parse_file(path)
        Arguments.settle(Native.spec_parse_file(Arguments.path(path)))
      end

      # Reads the spec a script carries in its comments
      # (<tt># USAGE ...</tt> lines), at +path+. Mirrors
      # <tt>Spec::parse_script</tt> (<tt>src/spec/mod.rs:309-324</tt>).
      #
      # [path] String, or an object that answers +to_path+.
      def self.parse_script(path)
        Arguments.settle(Native.spec_parse_script(Arguments.path(path)))
      end

      # Reads the spec a script's text carries in its comments. Mirrors
      # <tt>Spec::parse_script_str</tt> (<tt>src/spec/mod.rs:326-329</tt>).
      #
      # [text] String.
      def self.parse_script_str(text)
        Arguments.settle(Native.spec_parse_script_str(Arguments.string(text)))
      end

      # Reads a spec from +text+ as if from the file at +path+, which names
      # it in diagnostics and is where its includes are found. Mirrors
      # <tt>Spec::parse_str_with_path</tt> (<tt>src/spec/mod.rs:331-334</tt>).
      #
      # [text] String.
      # [path] String, or an object that answers +to_path+.
      def self.parse_str_with_path(text, path)
        Arguments.settle(Native.spec_parse_str_with_path(Arguments.string(text), Arguments.path(path)))
      end

      # As Spec.parse_str_with_path, reading +env+ in place of the process
      # environment where an include names a variable. Mirrors
      # <tt>Spec::parse_str_with_path_and_env</tt>
      # (<tt>src/spec/mod.rs:336-344</tt>).
      #
      # [text] String.
      # [path] String, or an object that answers +to_path+.
      # [env] Hash of String to String.
      def self.parse_str_with_path_and_env(text, path, env)
        Arguments.settle(
          Native.spec_parse_str_with_path_and_env(Arguments.string(text), Arguments.path(path), Arguments.env(env)),
        )
      end

      # Whether +value+ is +true+. Mirrors <tt>usage::spec::is_true</tt>
      # (<tt>src/spec/mod.rs:1709-1712</tt>), which the crate's serializer
      # uses.
      #
      # [value] +true+ or +false+.
      def self.is_true(value)
        Native.spec_is_true(value)
      end

      # Whether +value+ is +false+. Mirrors <tt>usage::spec::is_false</tt>
      # (<tt>src/spec/mod.rs:1714-1717</tt>).
      #
      # [value] +true+ or +false+.
      def self.is_false(value)
        Native.spec_is_false(value)
      end

      # The spec as KDL, which Spec.from_str reads back. Mirrors
      # <tt>impl Display for Spec</tt> (<tt>src/spec/mod.rs:1281-1643</tt>).
      def to_s
        Native.spec_to_s(self)
      end

      # usage's derived +Debug+ text for the spec, formatted by Rust.
      # +inspect+ stays Ruby's.
      def debug
        Native.spec_debug(self)
      end

      # The spec itself: it is frozen, and a copy could not be told from it.
      def dup
        self
      end

      # The spec itself; <tt>freeze: false</tt> raises +ArgumentError+,
      # since the spec cannot be unfrozen.
      def clone(freeze: nil)
        raise ArgumentError, "can't unfreeze #{self.class}" if freeze == false

        self
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
