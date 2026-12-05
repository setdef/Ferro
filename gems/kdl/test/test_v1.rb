# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: Apache-2.0
#++

require "test_helper"

# kdl's `v1` feature, which reads KDL version 1.0.0 through kdl 4.7.1
# (gems/kdl/docs/contributors/design.md, "Cargo features" and "KDL 1").
# A default build has no parse_v1, which TestFeatures checks, so these
# tests run in a build with the feature.
return unless Ferro::Kdl::FEATURES.include?("v1")

class TestV1 < Minitest::Test
  include KdlSuite

  Entry = Ferro::Kdl::KdlEntry
  Node = Ferro::Kdl::KdlNode
  Identifier = Ferro::Kdl::KdlIdentifier
  Value = Ferro::Kdl::KdlValue

  # In KDL 1, `true`, `false`, and `null` are values and a string is
  # quoted or a bare identifier; KDL 2 writes keywords with a `#`.
  V1_DOCUMENT = %(// a comment\nnode "arg" r#"raw"# 1_000 true null key=false {\n    child 0x10;\n}\n)

  def test_a_document_reads_kdl_1_and_prints_it_back_as_written
    document = KdlDocument.parse_v1(V1_DOCUMENT)

    assert_equal V1_DOCUMENT, document.to_s
    node = document.get("node")

    arguments = [
      Value::String.new("arg"),
      Value::String.new("raw"),
      Value::Integer.new(1000),
      Value::Bool.new(true),
      Value::Null,
    ]

    assert_equal arguments, node.entries.reject(&:name).map(&:value)
    assert_equal Value::Bool.new(false), node["key"]
    assert_equal Value::Integer.new(16), node.children.get("child")[0]
  end

  def test_kdl_2_does_not_read_kdl_1_s_keywords_and_kdl_1_does_not_read_kdl_2_s
    assert_raises(Kdl::KdlError) { KdlDocument.parse_v2("node true") }
    assert_equal Value::Bool.new(true), KdlDocument.parse_v1("node true").get("node")[0]
    assert_raises(Kdl::KdlError) { KdlDocument.parse_v1("node #true") }
  end

  def test_a_node_an_entry_and_an_identifier_read_kdl_1
    node = Node.parse_v1("node true key=null { child; }")

    assert_equal "node", node.name.value
    assert_equal Value::Bool.new(true), node[0]
    assert_equal Value::Null, node["key"]
    assert_equal "child", node.children.nodes.first.name.value
    assert_equal Value::Bool.new(true), Entry.parse_v1("true").value
    assert_equal Value::Null, Entry.parse_v1("key=null").value
    assert_equal "key", Entry.parse_v1("key=null").name.value
    assert_equal "foo", Identifier.parse_v1("foo").value
    assert_equal "foo bar", Identifier.parse_v1(%("foo bar")).value
  end

  def test_each_parser_raises_the_error_kdl_returns_with_its_span
    [[KdlDocument, "node 1."], [Node, "node 1."], [Entry, "1."], [Identifier, "1."]].each do |type, text|
      error = assert_raises(Kdl::KdlError, type.name) { type.parse_v1(text) }

      assert_equal text, error.input
      refute_empty error.diagnostics
      assert_kind_of Range, error.diagnostics.first.span
    end
  end

  def test_each_parser_answers_an_instance_of_its_receiver
    {
      Class.new(KdlDocument) => "a 1",
      Class.new(Node) => "a 1",
      Class.new(Entry) => "1",
      Class.new(Identifier) => "a",
    }.each do |subclass, text|
      parsed = subclass.parse_v1(text)

      assert_instance_of subclass, parsed
      refute_predicate parsed, :frozen? unless subclass < Identifier
    end
  end

  #--
  # SPDX-SnippetBegin
  # SPDX-License-Identifier: Apache-2.0
  # SPDX-SnippetCopyrightText: 2020 Kat Marchán
  # SPDX-SnippetComment: the v1_to_v2_format test of kdl 6.7.1
  #   src/entry.rs:642-696, ported
  #++

  # With `v1`, an entry's autoformat rewrites a kept format in KDL 2's
  # syntax (src/entry.rs:184-185).
  def test_a_v1_entry_autoformats_to_v2_syntax
    {
      %(r#"hello, world!"#) => %( #"hello, world!"#),
      %("hello, \\" world!") => %( "hello, \\" world!"),
      %("foo!`~.,<>") => " foo!`~.,<>",
      %("\nhello, world!") => %( """\n\nhello, world!\n"""),
      %(r#"\nhello, world!"#) => %( #"""\n\nhello, world!\n"""#),
      "true" => " #true",
      "false" => " #false",
      "null" => " #null",
      "1_234_567" => " 1_234_567",
      "1_234_567E-10" => " 1_234_567E-10",
    }.each do |v1, v2|
      entry = Entry.parse_v1(v1)
      entry.keep_format
      entry.autoformat

      assert_equal v2, entry.to_s, v1
    end
  end

  #--
  # SPDX-SnippetEnd
  #++

  #--
  # SPDX-SnippetBegin
  # SPDX-License-Identifier: Apache-2.0
  # SPDX-SnippetCopyrightText: 2020 Kat Marchán
  # SPDX-SnippetComment: the v1_v2_conversions test of kdl 6.7.1
  #   src/document.rs:1093-1180, ported. The test's detect_v1 and detect_v2
  #   assertions call crate-private functions, which the gem does not bind.
  #++

  CONVERSION_V1 = "\n#{<<~'KDL'}".freeze
    // If you'd like to override the default keybindings completely, be sure to change "keybinds" to "keybinds clear-defaults=true"
    keybinds {
        normal {
            // uncomment this and adjust key if using copy_on_select=false
            // bind "Alt c" { Copy; }
        }
        locked {
            bind "Ctrl g" { SwitchToMode "Normal"; }
        }
        resize {
            bind "Ctrl n" { SwitchToMode "Normal"; }
            bind "h" "Left" { Resize "Increase Left"; }
            bind "j" "Down" { Resize "Increase Down"; }
            bind "k" "Up" { Resize "Increase Up"; }
            bind "l" "Right" { Resize "Increase Right"; }
            bind "H" { Resize "Decrease Left"; }
            bind "J" { Resize "Decrease Down"; }
            bind "K" { Resize "Decrease Up"; }
            bind "L" { Resize "Decrease Right"; }
            bind "=" "+" { Resize "Increase"; }
            bind "-" { Resize "Decrease"; }
        }
    }
    // Plugin aliases - can be used to change the implementation of Zellij
    // changing these requires a restart to take effect
    plugins {
        tab-bar location="zellij:tab-bar"
        status-bar location="zellij:status-bar"
        welcome-screen location="zellij:session-manager" {
            welcome_screen true
        }
        filepicker location="zellij:strider" {
            cwd "\/"
        }
    }
    mouse_mode false
    mirror_session true
  KDL

  CONVERSION_V2 = "\n#{<<~KDL}".freeze
    // If you'd like to override the default keybindings completely, be sure to change "keybinds" to "keybinds clear-defaults=true"
    keybinds {
        normal {
            // uncomment this and adjust key if using copy_on_select=false
            // bind "Alt c" { Copy; }
        }
        locked {
            bind "Ctrl g" { SwitchToMode Normal; }
        }
        resize {
            bind "Ctrl n" { SwitchToMode Normal; }
            bind h Left { Resize "Increase Left"; }
            bind j Down { Resize "Increase Down"; }
            bind k Up { Resize "Increase Up"; }
            bind l Right { Resize "Increase Right"; }
            bind H { Resize "Decrease Left"; }
            bind J { Resize "Decrease Down"; }
            bind K { Resize "Decrease Up"; }
            bind L { Resize "Decrease Right"; }
            bind "=" + { Resize Increase; }
            bind - { Resize Decrease; }
        }
    }
    // Plugin aliases - can be used to change the implementation of Zellij
    // changing these requires a restart to take effect
    plugins {
        tab-bar location=zellij:tab-bar
        status-bar location=zellij:status-bar
        welcome-screen location=zellij:session-manager {
            welcome_screen #true
        }
        filepicker location=zellij:strider {
            cwd "/"
        }
    }
    mouse_mode #false
    mirror_session #true
  KDL

  def test_v1_to_v2_and_v2_to_v1_convert_the_crate_s_zellij_document
    assert_equal CONVERSION_V2, KdlDocument.v1_to_v2(CONVERSION_V1), "Converting a v1 doc to v2"
    assert_equal CONVERSION_V1, KdlDocument.v2_to_v1(CONVERSION_V2), "Converting a v2 doc to v1"
  end

  #--
  # SPDX-SnippetEnd
  #++

  def test_a_conversion_answers_a_new_utf_8_string_that_is_not_frozen
    [KdlDocument.v1_to_v2("node true\n"), KdlDocument.v2_to_v1("node #true\n")].each do |converted|
      assert_equal Encoding::UTF_8, converted.encoding
      refute_predicate converted, :frozen?
    end
    assert_equal "node #true\n", KdlDocument.v1_to_v2("node true\n")
    assert_equal "node true\n", KdlDocument.v2_to_v1("node #true\n")
    assert_equal "", KdlDocument.v1_to_v2("")
    assert_equal "", KdlDocument.v2_to_v1("")
  end

  def test_a_conversion_of_text_in_the_wrong_version_raises_the_error_kdl_returns
    {
      v1_to_v2: ["node #true", "node 1."],
      v2_to_v1: ["node true", "node 1."],
    }.each do |conversion, texts|
      texts.each do |text|
        error = assert_raises(Kdl::KdlError, "#{conversion} #{text}") { KdlDocument.public_send(conversion, text) }

        assert_equal text, error.input
        refute_empty error.diagnostics
        assert_kind_of Range, error.diagnostics.first.span
      end
    end
  end

  def test_a_conversion_takes_text_as_parse_does
    assert_raises(TypeError) { KdlDocument.v1_to_v2(nil) }
    assert_raises(TypeError) { KdlDocument.v2_to_v1(1) }
    assert_raises(EncodingError) { KdlDocument.v1_to_v2("node \xFF".b) }
    assert_equal %(node "é"), KdlDocument.v2_to_v1("node é".encode(Encoding::ISO_8859_1))
  end

  # ensure_v1 is what v2_to_v1 runs on a parsed document
  # (src/document.rs:394-399), so the two agree on any text.
  def test_ensure_v1_changes_a_document_as_v2_to_v1_does
    document = KdlDocument.parse_v2(CONVERSION_V2)

    assert_nil document.ensure_v1
    assert_equal CONVERSION_V1, document.to_s
    assert_equal KdlDocument.v2_to_v1(CONVERSION_V2), document.to_s
  end

  def test_ensure_v1_reaches_a_node_s_name_entries_and_children
    node = Node.parse(%[(t)"my node" #true "plain" key=#null #"raw"# { child #false; }])

    assert_nil node.ensure_v1
    assert_equal %[(t)"my node" true "plain" key=null r#"raw"# { child false; }], node.to_s
  end

  def test_ensure_v1_writes_an_entry_as_kdl_1_does
    {
      "#true" => "true",
      " #false" => " false",
      "key=#null" => "key=null",
      " plain" => %( "plain"),
      %( #"raw"#) => %( r#"raw"#),
      " 0xff" => " 0xff",
      " 1.5e3" => " 1.5e3",
    }.each do |v2, v1|
      entry = Entry.parse(v2)

      assert_nil entry.ensure_v1, v2
      assert_equal v1, entry.to_s, v2
    end
  end

  # An entry that kept no format is written from its value, with an Integer
  # cut to an i64 by `*i as i64` (src/entry.rs:371), which the crate does and
  # the gem keeps; one that kept its text keeps it (src/entry.rs:290-340).
  def test_ensure_v1_cuts_an_integer_without_a_format_to_an_i64
    {
      2 ** 63 => " -9223372036854775808",
      2 ** 64 => " 0",
      (2 ** 64) + 5 => " 5",
      -(2 ** 63) - 1 => " 9223372036854775807",
      (2 ** 63) - 1 => " 9223372036854775807",
      7 => " 7",
    }.each do |integer, text|
      entry = Entry.new(integer)

      assert_nil entry.ensure_v1
      assert_equal text, entry.to_s, integer.to_s
    end
    kept = Entry.parse(" 18446744073709551616")
    kept.ensure_v1

    assert_equal " 18446744073709551616", kept.to_s
    assert_equal Value::Integer.new(2 ** 64), kept.value
  end

  def test_each_ensure_v1_refuses_a_frozen_receiver
    [KdlDocument.parse_v2("a #true"), Node.parse("a #true"), Entry.parse("#true")].each do |frozen|
      frozen.freeze
      error = assert_raises(FrozenError, frozen.class.name) { frozen.ensure_v1 }

      assert_same frozen, error.receiver
    end
  end

  def test_ensure_v1_does_not_change_a_copy_or_what_a_reader_answered
    document = KdlDocument.parse_v2("a #true")
    copy = document.dup
    read = document.nodes.first
    document.ensure_v1

    assert_equal "a true", document.to_s
    assert_equal "a #true", copy.to_s
    assert_equal "a #true", read.to_s
  end

  def test_the_parse_releases_the_gvl
    big = "node 1 2 3 key=\"value\"\n" * 20_000
    worker = Thread.new { KdlDocument.parse_v1(big) }
    wakes = 0
    while worker.alive?
      sleep 0.001
      wakes += 1
    end

    assert_operator wakes, :>, 20
    assert_equal big, worker.value.to_s
  end

  # kdl 4.7.1's parser recurses about 424 levels to a MiB of stack, so a
  # Ruby thread's 1 MiB cannot read this; the gem's large stack can, and
  # the conversion to kdl 6.7.1's tree clones each level's subtree, so the
  # memory grows with the square of the depth
  # (gems/kdl/docs/contributors/design.md, "KDL 1").
  def test_a_document_nested_deeper_than_a_ruby_thread_s_stack_parses_on_another_thread
    depth = 700
    script = <<~RUBY
      text = ("a {\\n" * #{depth}) + ("}\\n" * #{depth})
      document = Ferro::Kdl::KdlDocument.parse_v1(text)
      node = Ferro::Kdl::KdlNode.parse_v1(text)
      [document.to_s == text, node.to_s == text]
    RUBY

    assert_equal [true, true], in_child("Thread.new { #{script} }.value")
  end

  # The conversions and ensure_v1 recurse over the levels as the calls they
  # are made of do, so they run on the gem's large stack. v1_to_v2 reaches as
  # deep as parse_v1, and its memory grows with the square of the depth, so
  # 700 levels, deeper than a Ruby thread's 1 MiB holds for kdl 4.7.1's parse.
  def test_v1_to_v2_converts_a_document_nested_deeper_than_a_ruby_thread_s_stack_on_another_thread
    script = <<~RUBY
      text = ("a {\\n" * 700) + ("}\\n" * 700)
      converted = Ferro::Kdl::KdlDocument.v1_to_v2(text)
      [converted == text, converted.scan("{").size]
    RUBY

    assert_equal [true, 700], in_child("Thread.new { #{script} }.value")
  end

  # v2_to_v1 reaches as deep as KDL 2's parse (about 165 levels to a MiB, and
  # ensure_v1 takes about 2 KB a level), so 12,000 levels cannot run on a
  # Ruby thread's stack.
  def test_v2_to_v1_converts_a_document_nested_deeper_than_a_ruby_thread_s_stack_on_another_thread
    script = <<~RUBY
      text = ("a #true {" * 12_000) + ("}" * 12_000)
      converted = Ferro::Kdl::KdlDocument.v2_to_v1(text)
      [converted == text.gsub("#true", "true"), converted.scan("{").size]
    RUBY

    assert_equal [true, 12_000], in_child("Thread.new { #{script} }.value")
  end

  def test_ensure_v1_reaches_a_document_and_a_node_nested_deeper_than_a_ruby_thread_s_stack_on_another_thread
    script = <<~RUBY
      text = ("a #true {" * 12_000) + ("}" * 12_000)
      document = Ferro::Kdl::KdlDocument.parse_v2(text)
      node = Ferro::Kdl::KdlNode.parse(text)
      expected = text.gsub("#true", "true")
      [document.ensure_v1, node.ensure_v1, document.to_s == expected, node.to_s == expected]
    RUBY

    assert_equal [nil, nil, true, true], in_child("Thread.new { #{script} }.value")
  end

  def test_the_conversions_release_the_gvl
    v1 = "node 1 2 3 key=\"value\" true\n" * 20_000
    v2 = "node 1 2 3 key=value #true\n" * 20_000
    [[:v1_to_v2, v1, v2], [:v2_to_v1, v2, v1]].each do |conversion, text, converted|
      worker = Thread.new { KdlDocument.public_send(conversion, text) }
      wakes = 0
      while worker.alive?
        sleep 0.001
        wakes += 1
      end

      assert_operator wakes, :>, 20, conversion.to_s
      assert_equal converted, worker.value, conversion.to_s
    end
  end
end
