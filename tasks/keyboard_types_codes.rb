# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

require "json"
require "open3"

# Generates ferro-global_hotkey's Hotkey::Code from keyboard-types' source.
#
# keyboard-types' +Code+ has 216 variants, each with its rustdoc. Writing
# the Ruby constants by hand would invite a missed or misordered one, so
# <tt>rake codes:global_hotkey</tt> writes
# <tt>gems/global_hotkey/lib/ferro/global_hotkey/hotkey/code.rb</tt> and the
# signatures beside it, which carry the documentation, from the
# keyboard-types that gem's Cargo.lock pins, and a tooling test checks the
# committed files are what this writes.
class KeyboardTypesCodes
  # One variant: its name, its rustdoc lines, and its deprecation note.
  Variant = Data.define(:name, :docs, :deprecated)

  # The generated files, relative to the repository: the constants, and
  # their signatures with their documentation.
  TARGET = "gems/global_hotkey/lib/ferro/global_hotkey/hotkey/code.rb"
  SIG_TARGET = "gems/global_hotkey/sig/ferro/global_hotkey/hotkey/code.rbs"

  # The gem whose lockfile pins keyboard-types.
  GEM_DIR = "gems/global_hotkey"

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
  # characters, and the curly apostrophe a straight one.
  def self.markdown(line)
    line.gsub(/\[`([A-Za-z0-9]+)`\]\[Code::\1\]/) { Regexp.last_match(1) }
      .gsub(%r{<span class="unicode">(.*?)</span>}) { Regexp.last_match(1) }
      .gsub(%r{(?<=[.!?])<br/>}, " ")
      .gsub("<br/>", "; ")
      .gsub("\u2019", "'")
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
    # A deprecated variant is bound and documented like the rest, as every
    # public item of the crate is (docs/contributors/design/translation.md),
    # with its deprecation and the warning Ruby gives for it.
    if variant.deprecated
      warning = "Ruby warns when code refers to this constant, once `Warning[:deprecated]` is true; " \
        "Code.from_str and HotKey.from_str answer it without a warning."
      docs += ["", "Deprecated: #{variant.deprecated}. #{warning}"]
    end
    docs
  end

  # The constants of code.rb, in keyboard-types' order.
  def self.constants(variants)
    variants.each_with_index.map do |variant, index|
      "        #{variant.name} = new(:#{variant.name}, #{index})\n"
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
    head = SIG_HEAD.gsub("@COUNT@", variants.size.to_s).gsub("@VERSION@", version)
    "#{head}#{declarations(variants)}\n#{SIG_TAIL.gsub('@VERSION@', version)}"
  end

  # Writes code.rb and code.rbs from the locked keyboard-types.
  def self.write(root = Dir.pwd)
    dir, version = locked(File.join(root, GEM_DIR))
    variants = variants(File.read(File.join(dir, "src/code.rs")))
    File.write(File.join(root, TARGET), render(variants, version))
    File.write(File.join(root, SIG_TARGET), render_sig(variants, version))
  end

  #--
  # REUSE-IgnoreStart
  #++
  HEAD = <<~RUBY
    # frozen_string_literal: true

    #--
    # SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
    # SPDX-License-Identifier: Apache-2.0 OR MIT
    #++

    #--
    # Generated by tasks/keyboard_types_codes.rb (rake codes:global_hotkey)
    # from keyboard-types @VERSION@ src/code.rs. Do not edit by hand.
    #++

    module Ferro
      module GlobalHotkey
        module Hotkey
          class Code
            include Comparable

            private_class_method :new

            def initialize(name, index) # :nodoc:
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

            def max(other)
              Ordering.greater?(self, other) ? self : other
            end

            def min(other)
              Ordering.greater?(self, other) ? other : self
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

            def self.default
              Unidentified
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
    # SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
    # SPDX-License-Identifier: Apache-2.0 OR MIT

    module Ferro
      module GlobalHotkey
        module Hotkey
          # The physical position of a key, such as KeyQ or F19: one constant
          # for each of the @COUNT@ keys keyboard-types defines.
          #
          # A hotkey has a key, but "the key" means different things: the
          # character it types depends on the layout, so `Z` on a US keyboard is
          # `Y` on a German one. A global hotkey needs the key in the same place
          # on every keyboard.
          #
          # A Code stands for that place. The names are based on the US keyboard. If
          # the key is not present on US keyboards, a name from another layout is
          # used. The names follow the W3C specification of key codes
          # (https://w3c.github.io/uievents-code/). Each constant is the only
          # instance of its code: there is no `new`, Code.from_str finds a
          # constant by its exact name, and `dup`, `clone`, and Marshal answer
          # the constant itself. Codes compare in keyboard-types' order, which
          # #to_i gives, and work as Hash keys. A Code can be shared with other
          # Ractors.
          #
          # Hyper, Super, and Turbo are deprecated: Ruby warns when code refers
          # to one, once `Warning[:deprecated]` is true. keyboard-types says to use
          # Meta instead: the codes of the Meta keys are MetaLeft and MetaRight,
          # and the modifier is Modifiers::META.
          #
          # Not every platform can register every key. macOS has no code for
          # F21 to F35, an X server registers only the keys its keyboard map
          # holds, and registering another raises Error::FailedToRegister.
          #
          # Mirrors keyboard-types' `Code`
          # ([src/code.rs:13-488](https://docs.rs/crate/keyboard-types/@VERSION@/source/src/code.rs#13-488)),
          # which the global-hotkey crate re-exports as `hotkey::Code`. It is a
          # Rust enum, a type with a fixed set of values, and each constant is
          # one of them. keyboard-types derives `Copy` for it, so Rust copies a
          # code wherever it goes, and `Eq`, `Ord`, and `Hash`, which `==`, `<=>`,
          # `eql?`, and `hash` follow. The enum is `non_exhaustive`: a later
          # keyboard-types may add codes, and this class then gains constants.
          # The examples on this page start from
          # `Hotkey = Ferro::GlobalHotkey::Hotkey`.
          #
          # ### Examples
          #
          #     Hotkey = Ferro::GlobalHotkey::Hotkey
          #
          #     Hotkey::Code::KeyR.to_s # => "KeyR"
          #     Hotkey::Code.from_str("F19").equal?(Hotkey::Code::F19) # => true
          #     Hotkey::Code::KeyA < Hotkey::Code::KeyB # => true
          #     { Hotkey::Code::KeyR => :record }[Hotkey::Code.from_str("KeyR")] # => :record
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

            # The Code named exactly `string`, such as `"KeyA"` or `"F19"`, as
            # keyboard-types' `FromStr` reads it
            # ([src/code.rs:716-942](https://docs.rs/crate/keyboard-types/@VERSION@/source/src/code.rs#716-942)).
            # It answers a constant of Code, whatever class you call it on.
            # Case counts, and nothing else matches: `"keya"`, `"A"`, and `""`
            # raise UnrecognizedCodeError. HotKey.from_str, which reads `"a"`
            # and `"Esc"` too, is the reader for text people type. A `string`
            # that is no String and has no `to_str`, such as a Symbol, raises
            # `TypeError`
            # ([the Exceptions section of
            # Ferro::GlobalHotkey](rdoc-ref:Ferro::GlobalHotkey@Exceptions)).
            #
            # string
            # :   String, the code's name.
            #
            #
            # ### Examples
            #
            #     Hotkey::Code.from_str("Space").equal?(Hotkey::Code::Space) # => true
            #
            #     Hotkey::Code.from_str("A")
            #     # raises Ferro::GlobalHotkey::Hotkey::UnrecognizedCodeError: Unrecognized code
            #
            #     Hotkey::Code.from_str(:KeyA)
            #     # raises TypeError: no implicit conversion of Symbol into String
            def self.from_str: (String string) -> Code
            # The code `Unidentified`: keyboard-types implements `Default` for
            # `Code` with it
            # ([src/lib.rs:43-47](https://docs.rs/crate/keyboard-types/@VERSION@/source/src/lib.rs#43-47)),
            # and global-hotkey re-exports `Code`, so Rust code calls
            # `Code::default()` with nothing else to import. `Default` is Rust's
            # value for a type when none is given. It answers that constant,
            # whatever class you call it on.
            #
            # ### Example
            #
            #     Hotkey::Code.default.equal?(Hotkey::Code::Unidentified) # => true
            def self.default: () -> Code
            # The constant named `name`, which Marshal calls to load a dumped
            # code, so it loads as the same constant (#_dump).
            #
            # name
            # :   String, a dumped code's name.
            #
            #
            # ### Example
            #
            #     Hotkey::Code._load("KeyA").equal?(Hotkey::Code::KeyA) # => true
            def self._load: (String name) -> Code

            # The code's name, such as `"KeyA"`, which Code.from_str reads back.
            # Mirrors keyboard-types' `Display`, Rust's conversion to text
            # ([src/code.rs:491-714](https://docs.rs/crate/keyboard-types/@VERSION@/source/src/code.rs#491-714)).
            #
            # ### Example
            #
            #     "\#{Hotkey::Code::KeyA}" # => "KeyA"
            def to_s: () -> String
            # The code's name, which Marshal writes for a dumped code, so a
            # code loads as the same constant and keeps its identity, order, and
            # hash.
            #
            # ### Example
            #
            #     Marshal.load(Marshal.dump(Hotkey::Code::KeyA)).equal?(Hotkey::Code::KeyA) # => true
            def _dump: (Integer level) -> String
            # The code itself. A Code is frozen and is the only instance of its
            # code, so a copy could not differ from it, as Ruby answers for an
            # Integer; Object#dup would make a second, unfrozen object that is
            # no Hash key for the constant. In Rust the type is `Copy`
            # ([src/code.rs:22](https://docs.rs/crate/keyboard-types/@VERSION@/source/src/code.rs#22)),
            # and a copy equals its original.
            #
            # ### Example
            #
            #     Hotkey::Code::KeyA.dup.equal?(Hotkey::Code::KeyA) # => true
            def dup: () -> self
            # The code itself, as #dup is. `clone(freeze: false)` raises
            # `ArgumentError`, as it does for an Integer, since every Code is
            # frozen.
            #
            # freeze
            # :   `true` or `nil`; `false` raises `ArgumentError`.
            #
            #
            # ### Examples
            #
            #     Hotkey::Code::KeyA.clone.equal?(Hotkey::Code::KeyA) # => true
            #
            #     Hotkey::Code::KeyA.clone(freeze: false)
            #     # raises ArgumentError: can't unfreeze Ferro::GlobalHotkey::Hotkey::Code
            def clone: (?freeze: bool?) -> self
            # The text Rust prints for the code with `{:?}`, its debugging
            # format: the code's name. `inspect` stays Ruby's. Mirrors the
            # `Debug` keyboard-types derives
            # ([src/code.rs:22](https://docs.rs/crate/keyboard-types/@VERSION@/source/src/code.rs#22)).
            #
            # ### Example
            #
            #     Hotkey::Code::KeyA.debug # => "KeyA"
            def debug: () -> String
            # The code's place in keyboard-types' list, from 0: the number
            # Rust's `code as u32` gives. The crate puts it in the low bits of
            # every HotKey#id that HotKey.new computes.
            #
            # ### Examples
            #
            #     Hotkey::Code::KeyA.to_i # => 19
            #     Hotkey::HotKey.new(nil, Hotkey::Code::KeyA).id # => 19
            def to_i: () -> Integer
            # Orders codes by their place in keyboard-types' list, as the order
            # keyboard-types derives (`Ord`) does; `nil` for anything but a
            # Code. With Comparable, this gives `<` and the rest, and `<` with
            # another class raises `ArgumentError`.
            #
            # other
            # :   Object.
            #
            #
            # ### Examples
            #
            #     Hotkey::Code::KeyA <=> Hotkey::Code::KeyB # => -1
            #     Hotkey::Code::KeyA <=> "KeyA" # => nil
            def <=>: (Object other) -> Integer?
            # The greater of the receiver and `other` by #<=>, as `Ord::max`
            # answers it: one of the two objects, not a copy. On a tie it answers
            # `other`, where Ruby's `[a, b].max` answers `a`. Raises `TypeError`
            # unless `other` is a Hotkey::Code. Mirrors the crate's `Ord`
            # (`#[derive(Ord, PartialOrd)]` on `Code`, [src/code.rs:22](https://docs.rs/crate/keyboard-types/@VERSION@/source/src/code.rs#22)).
            #
            # other
            # :   A Hotkey::Code.
            #
            #
            # ### Example
            #
            #     key_a = Hotkey::Code::KeyA
            #     key_b = Hotkey::Code::KeyB
            #     key_a.max(key_b).equal?(key_b) # => true
            #     key_a.max(key_a).equal?(key_a) # => true
            #     key_a.max(1) # raises TypeError: wrong argument type Integer (expected Ferro::GlobalHotkey::Hotkey::Code)
            def max: (self other) -> self
            # The lesser of the receiver and `other` by #<=>, as `Ord::min`
            # answers it: one of the two objects, not a copy. On a tie it answers
            # the receiver, where Ruby's `[a, b].min` answers `a`. Raises `TypeError`
            # unless `other` is a Hotkey::Code. Mirrors the crate's `Ord`
            # (`#[derive(Ord, PartialOrd)]` on `Code`, [src/code.rs:22](https://docs.rs/crate/keyboard-types/@VERSION@/source/src/code.rs#22)).
            #
            # other
            # :   A Hotkey::Code.
            #
            #
            # ### Example
            #
            #     key_a = Hotkey::Code::KeyA
            #     key_b = Hotkey::Code::KeyB
            #     key_a.min(key_b).equal?(key_a) # => true
            #     key_a.min(key_a).equal?(key_a) # => true
            #     key_a.min(1) # raises TypeError: wrong argument type Integer (expected Ferro::GlobalHotkey::Hotkey::Code)
            def min: (self other) -> self

          end
        end
      end
    end
  RBS
  #--
  # REUSE-IgnoreEnd
  #++
end
