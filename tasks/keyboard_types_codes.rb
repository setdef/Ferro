# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

require "json"
require "open3"

# Generates ferro-global-hotkey's Hotkey::Code from keyboard-types' source.
#
# keyboard-types' +Code+ has 216 variants, each with its rustdoc. Writing
# the Ruby constants by hand would invite a missed or misordered one, so
# <tt>rake codes:global-hotkey</tt> writes
# <tt>gems/global-hotkey/lib/ferro/global_hotkey/hotkey/code.rb</tt> and the
# signatures beside it, which carry the documentation, from the
# keyboard-types that gem's Cargo.lock pins, and a tooling test checks the
# committed files are what this writes
# (doc/contributors/design/gems/global-hotkey.md, "Code").
class KeyboardTypesCodes
  # One variant: its name, its rustdoc lines, and its deprecation note.
  Variant = Data.define(:name, :docs, :deprecated)

  # The generated files, relative to the repository: the constants, and
  # their signatures with their documentation.
  TARGET = "gems/global-hotkey/lib/ferro/global_hotkey/hotkey/code.rb"
  SIG_TARGET = "gems/global-hotkey/sig/ferro/global_hotkey/hotkey/code.rbs"

  # The gem whose lockfile pins keyboard-types.
  GEM_DIR = "gems/global-hotkey"

  # The directory and version of the locked keyboard-types, read from
  # cargo metadata in +gem_dir+.
  def self.locked(gem_dir = GEM_DIR)
    output, status = Open3.capture2("cargo", "metadata", "--format-version", "1", "--offline", "--locked",
      chdir: gem_dir)
    raise "cargo metadata failed in #{gem_dir}" unless status.success?

    package = JSON.parse(output).fetch("packages").find { |entry| entry["name"] == "keyboard-types" }
    raise "#{gem_dir} does not lock keyboard-types" unless package

    [File.dirname(package.fetch("manifest_path")), package.fetch("version")]
  end

  # The variants of +Code+ in +source+, keyboard-types' <tt>src/code.rs</tt>,
  # in declaration order.
  def self.variants(source)
    body = source[/pub enum Code \{\n(.*?)\n\}/m, 1] or raise "no enum Code in the source"
    docs = []
    deprecated = nil
    body.each_line.filter_map do |line|
      text = line.strip
      if text.start_with?("///")
        docs << text.sub(%r{\A/// ?}, "")
        nil
      elsif text.start_with?("#[deprecated")
        deprecated = text[/"(.*)"/, 1]
        nil
      elsif text.start_with?("#[") || text.empty? then nil
      elsif (name = text[/\A([A-Za-z0-9]+),\z/, 1])
        variant = Variant.new(name:, docs:, deprecated:)
        docs = []
        deprecated = nil
        variant
      else raise "unrecognized line in enum Code: #{text}"
      end
    end
  end

  # A rustdoc line as Markdown, which RDoc reads on a signature: links
  # become the variant's name, +kbd+ a code span, and HTML entities their
  # characters.
  def self.markdown(line)
    line.gsub(/\[`([A-Za-z0-9]+)`\]\[Code::\1\]/) { Regexp.last_match(1) }
      .gsub(%r{<span class="unicode">(.*?)</span>}) { Regexp.last_match(1) }
      .gsub("<br/>", "; ")
      .gsub(%r{<kbd>(.*?)</kbd>}) { code_span(entities(Regexp.last_match(1))) }
      .then { |text| entities(text) }
  end

  # +text+ with its HTML entities decoded.
  def self.entities(text)
    text.gsub("&lt;", "<").gsub("&gt;", ">").gsub("&amp;", "&")
  end

  # A Markdown code span of +code+, with doubled backticks around one that
  # holds a backtick.
  def self.code_span(code)
    code.include?("`") ? "`` #{code} ``" : "`#{code}`"
  end

  # +text+ wrapped to +width+ between words, never opening a line with a
  # word Markdown would read as the start of a block.
  def self.wrap(text, width)
    text.split(/ +/).each_with_object([+""]) do |word, lines|
      line = lines.last
      if !line.empty? && line.size + 1 + word.size > width && !word.match?(/\A(?:[#>:=|]|[-+*]\z|\d+[.)])/)
        lines << word.dup
      else
        line << " " unless line.empty?
        line << word
      end
    end
  end

  # The documentation of +variant+, in Markdown paragraphs: rustdoc's
  # lines, each paragraph's joined to one.
  def self.docs(variant)
    docs = variant.docs.chunk_while { |a, b| !a.empty? && !b.empty? }
      .flat_map { |lines| lines.first.empty? ? lines : [lines.map { |line| markdown(line) }.join(" ")] }
    docs = ["The key whose W3C code value is `#{variant.name}`; keyboard-types describes it no further."] if docs.empty?
    # A deprecated variant is bound, since Tauri re-exports Code whole and
    # global-hotkey's parser returns one, but kept out of the documented
    # API (doc/contributors/design/translation.md).
    docs += ["", "Deprecated: #{variant.deprecated}."] if variant.deprecated
    docs
  end

  # The constants of code.rb, in keyboard-types' order.
  def self.constants(variants)
    variants.each_with_index.map do |variant, index|
      nodoc = variant.deprecated ? " # :nodoc:" : ""
      "        #{variant.name} = new(:#{variant.name}, #{index})#{nodoc}\n"
    end.join
  end

  # The constants' declarations in code.rbs, each with its documentation.
  def self.declarations(variants)
    variants.map do |variant|
      comment = docs(variant).flat_map { |line| line.empty? ? [""] : wrap(line, 68) }
        .map { |line| line.empty? ? "        #\n" : "        # #{line}\n" }.join
      "#{comment}        #{variant.name}: Code\n"
    end.join
  end

  # The whole of code.rb for +variants+ of keyboard-types +version+.
  def self.render(variants, version)
    deprecated = variants.select(&:deprecated).map { |variant| ":#{variant.name}" }.join(", ")
    "#{HEAD.gsub('@VERSION@', version)}#{constants(variants)}\n#{TAIL.gsub('@DEPRECATED@', deprecated)}"
  end

  # The whole of code.rbs for +variants+ of keyboard-types +version+.
  def self.render_sig(variants, version)
    "#{SIG_HEAD.gsub('@COUNT@', variants.size.to_s).gsub('@VERSION@', version)}#{declarations(variants)}\n#{SIG_TAIL}"
  end

  # Writes code.rb and code.rbs from the locked keyboard-types.
  def self.write(root = Dir.pwd)
    dir, version = locked(File.join(root, GEM_DIR))
    variants = variants(File.read(File.join(dir, "src/code.rs")))
    File.write(File.join(root, TARGET), render(variants, version))
    File.write(File.join(root, SIG_TARGET), render_sig(variants, version))
  end

  HEAD = <<~RUBY
    # frozen_string_literal: true

    #--
    # SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
    # SPDX-License-Identifier: Apache-2.0 OR MIT
    #++

    #--
    # Generated by tasks/keyboard_types_codes.rb (rake codes:global-hotkey)
    # from keyboard-types @VERSION@ src/code.rs. Do not edit by hand.
    #++

    module Ferro
      module GlobalHotkey
        module Hotkey
          class Code
            include Comparable

            private_class_method :new

            def initialize(name, index)
              @name = name
              @index = index
              freeze
            end

            def to_s
              @name.to_s
            end

            def debug
              Native.code_debug(@name.to_s)
            end

            def to_i
              @index
            end

            def <=>(other)
              @index <=> other.to_i if other.is_a?(Code)
            end

            def dup
              self
            end

            def clone(freeze: true)
              raise ArgumentError, "can't unfreeze \#{self.class}" if freeze == false

              self
            end

            def _dump(_level)
              @name.to_s
            end

            def self._load(name)
              from_str(name)
            end

            def self.from_str(string)
              ALL.fetch(GlobalHotkey.__send__(:settle, Native.code_from_str(string)))
            end

            #--
            # SPDX-SnippetBegin
            # SPDX-License-Identifier: MIT OR Apache-2.0
            # SPDX-SnippetCopyrightText: 2017 Pyfisch
            # SPDX-SnippetComment: Code's variants and their docs from
            #   keyboard-types @VERSION@ src/code.rs:13-489
            #++

  RUBY

  TAIL = <<~RUBY
            #--
            # SPDX-SnippetEnd
            #++

            ALL = constants(false).map { |name| const_get(name, false) }.select { |value| value.is_a?(Code) }.sort.freeze
            private_constant :ALL

            deprecate_constant @DEPRECATED@
          end
        end
      end
    end
  RUBY

  SIG_HEAD = <<~RBS
    # SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
    # SPDX-License-Identifier: Apache-2.0 OR MIT

    module Ferro
      module GlobalHotkey
        module Hotkey
          # The physical position of a key.
          #
          # A shortcut names a key, but "the key" means different things: the
          # character it types depends on the layout, so `Z` on a US keyboard is
          # `Y` on a German one. A global shortcut wants the key in the same place
          # on every keyboard.
          #
          # A Code names that place. The names are based on the US keyboard. If
          # the key is not present on US keyboards, a name from another layout is
          # used. Each of the @COUNT@ constants is one of keyboard-types' variants,
          # after the W3C specification (https://w3c.github.io/uievents-code/), in
          # keyboard-types' order, which is the order `<=>` uses.
          # `Hyper`, `Super`, and `Turbo` are deprecated, so naming one warns when
          # `Warning[:deprecated]` is on.
          #
          # Not every platform can register every key: macOS has no code for F21
          # to F35, for one. Registering such a key raises
          # Error::FailedToRegister.
          #
          # Mirrors keyboard-types' `Code` (`src/code.rs:13-489`),
          # which global-hotkey re-exports as `hotkey::Code`.
          #
          # ### Examples
          #
          #     code = Ferro::GlobalHotkey::Hotkey::Code
          #     code::KeyQ.to_s # => "KeyQ"
          #     code.from_str("F19") # => code::F19
          #     code::KeyA < code::KeyB # => true
          class Code
            include Comparable

            #--
            # SPDX-SnippetBegin
            # SPDX-License-Identifier: MIT OR Apache-2.0
            # SPDX-SnippetCopyrightText: 2017 Pyfisch
            # SPDX-SnippetComment: Code's variants and their docs from
            #   keyboard-types @VERSION@ src/code.rs:13-489
            #++

  RBS

  SIG_TAIL = <<~RBS
            #--
            # SPDX-SnippetEnd
            #++

            @name: Symbol
            @index: Integer

            # Creates the code named `name` at `index` in keyboard-types' order.
            # The constants are the only instances.
            #
            # name
            # :   Symbol, the keyboard-types variant's name.
            #
            # index
            # :   Integer, its discriminant.
            private def self.new: (Symbol name, Integer index) -> instance

            # The Code named `string`, by keyboard-types' `FromStr`: its exact W3C
            # name, such as `"KeyA"`. Anything else raises
            # UnrecognizedCodeError.
            #
            # string
            # :   String.
            #
            #
            # ### Example
            #
            #     Ferro::GlobalHotkey::Hotkey::Code.from_str("Space") # => Ferro::GlobalHotkey::Hotkey::Code::Space
            def self.from_str: (String string) -> Code
            # The constant named `name`, for Marshal.
            #
            # name
            # :   String, a dumped code's name.
            #
            #
            # ### Example
            #
            #     Ferro::GlobalHotkey::Hotkey::Code._load("KeyA") # => Ferro::GlobalHotkey::Hotkey::Code::KeyA
            def self._load: (String name) -> Code

            def initialize: (Symbol name, Integer index) -> void
            # The code's W3C name, keyboard-types' `Display` text.
            #
            # ### Example
            #
            #     Ferro::GlobalHotkey::Hotkey::Code::KeyA.to_s # => "KeyA"
            def to_s: () -> String
            # The code's name, for Marshal: a dumped code loads as the same
            # constant, so it keeps its identity, order, and hash.
            #
            # ### Example
            #
            #     Marshal.load(Marshal.dump(Ferro::GlobalHotkey::Hotkey::Code::KeyA)).equal?(Ferro::GlobalHotkey::Hotkey::Code::KeyA) # => true
            def _dump: (Integer level) -> String
            # The value itself. keyboard-types derives `Copy` for Code
            # (`src/code.rs:22`), so a Rust copy equals its original.
            # This value is frozen, so a copy would be the same value, as Ruby
            # answers for an Integer, and one that Object#dup made would be a
            # second, unfrozen object, which no Ractor may share.
            #
            # ### Example
            #
            #     Ferro::GlobalHotkey::Hotkey::Code::KeyA.dup.equal?(Ferro::GlobalHotkey::Hotkey::Code::KeyA) # => true
            def dup: () -> self
            # The value itself, as #dup is. Asking for an unfrozen clone raises
            # `ArgumentError`, as it does for an Integer, since every Code is
            # frozen.
            #
            # freeze
            # :   `true`, `false`, or `nil`, as Object#clone takes it.
            #
            #
            # ### Example
            #
            #     Ferro::GlobalHotkey::Hotkey::Code::KeyA.clone.equal?(Ferro::GlobalHotkey::Hotkey::Code::KeyA) # => true
            def clone: (?freeze: bool?) -> self
            # keyboard-types' derived `Debug` text for this code, formatted by
            # Rust: the variant's name (`src/code.rs:22`). `inspect`
            # stays Ruby's.
            #
            # ### Example
            #
            #     Ferro::GlobalHotkey::Hotkey::Code::KeyA.debug # => "KeyA"
            def debug: () -> String
            # The code's integer value, Rust's `Code::KeyA as u32`: its
            # place in keyboard-types' list, which global-hotkey puts in the low
            # bits of every HotKey#id.
            #
            # ### Example
            #
            #     Ferro::GlobalHotkey::Hotkey::Code::KeyA.to_i # => 19
            def to_i: () -> Integer
            # Orders codes as keyboard-types derives `Ord`: by their place in its
            # list. `nil` for anything but a Code.
            #
            # other
            # :   Object.
            #
            #
            # ### Example
            #
            #     Ferro::GlobalHotkey::Hotkey::Code::KeyA <=> Ferro::GlobalHotkey::Hotkey::Code::KeyB # => -1
            def <=>: (Object other) -> Integer?

          end
        end
      end
    end
  RBS
end
