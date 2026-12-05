# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: Apache-2.0
#++

require "test_helper"

# The README's examples say what the gem does.
class TestReadme < Minitest::Test
  include KdlSuite

  README = File.read(File.join(KdlSuite::ROOT, "README.rdoc"))

  def test_the_first_example_prints_the_document_back_and_reports_the_fault
    text = README[/^  text = <<~KDL\n(.*?)^  KDL\n/m, 1].gsub(/^ {4}/, "")

    assert_equal text, KdlDocument.parse(text).to_s
    assert_includes README, "document.to_s == text # => true"

    error = assert_raises(Kdl::KdlError) { KdlDocument.parse("foo 1.") }
    diagnostic = error.diagnostics.first

    assert_equal "Failed to parse KDL document", error.message
    assert_equal "Non-digit character found after the '.' of a float", diagnostic.message
    assert_equal "not float", diagnostic.label
    assert_equal 4...6, diagnostic.span
    assert_equal "1.", error.input.byteslice(diagnostic.span)
    [
      "# => \"Non-digit character found after the '.' of a float\"",
      "# => \"not float\"",
      "# => 4...6",
      "# => \"1.\"",
].each { |line| assert_includes README, line }
  end

  def test_the_print_example
    text = %(// build settings\nname "shop"  /* the site */ version=2\n)

    assert_equal text, KdlDocument.parse(text).to_s
    assert_includes README, %(text = %(// build settings\\nname "shop"  /* the site */ version=2\\n))
  end

  def test_the_data_example
    text = README[/^  data = Ferro::Kdl::De\.from_str\(<<~KDL\)\n(.*?)^  KDL\n/m, 1].gsub(/^ {4}/, "")
    data = Kdl::De.from_str(text)

    assert_equal ["/a", "/b"], data["route"]
    assert_equal({ "email" => "a@example.com", "team" => "web" }, data["owner"])
    assert_includes README, %(data["route"] # => ["/a", "/b"])
    assert_includes README, %(data["owner"] # => {"email" => "a@example.com", "team" => "web"})
  end

  def test_the_writing_example
    text = Kdl::Se.to_string({
      "name" => "shop", "routes" => ["/a", "/b"], "owner" => { "team" => "web", "away" => false }
    })

    assert_includes README, <<~RUBY.gsub(/^/, "  ")
      text = Ferro::Kdl::Se.to_string({
        "name" => "shop", "routes" => ["/a", "/b"], "owner" => { "team" => "web", "away" => false }
      })
    RUBY
    assert_equal "name shop\nroutes \"/a\" \"/b\"\nowner{\nteam web\n}\n", text
    assert_includes README, "  text # => #{text.inspect}"
    assert_includes README, "  Ferro::Kdl::De.from_str(text) # => #{Kdl::De.from_str(text).inspect}"
  end

  def test_the_problems_example
    problems = lambda do |text|
      KdlDocument.parse(text)
      []
    rescue Kdl::KdlError => error
      error.diagnostics.map { |diagnostic| "#{error.input.byteslice(diagnostic.span)}: #{diagnostic}" }
    end

    assert_equal ["1asdf: Expected integer"], problems.call("Best\u{1F38A}est 1asdf 2")
    assert_empty problems.call(%(name "shop"))
    assert_includes README, %(# => ["1asdf: Expected integer"])
  end

  def test_the_nodes_example
    document = KdlDocument.parse(README[/^  document = Ferro::Kdl::KdlDocument.parse\(<<~KDL\)\n(.*?)^  KDL\n/m, 1]
      .gsub(/^ {4}/, ""))
    package = document.get("package")

    authors = package.children.get("authors")

    assert_equal %w[name edition authors], package.children.nodes.map { |node| node.name.value }
    assert_equal "version", package.children.get("name").ty.value
    assert_equal 2026, package.children.get_arg("edition").as_integer
    assert_equal 3, authors.entries.size
    assert_equal "Bob", authors[1].as_string
    assert authors["main"].as_bool
    assert_raises(IndexError) { authors[3] }
    assert_raises(KeyError) { authors["other"] }
    [
      %(package.children.nodes.map { |node| node.name.value } # => ["name", "edition", "authors"]),
      %(package.children.get("name").ty.value                 # => "version"),
      %(package.children.get_arg("edition").as_integer        # => 2026),
      %(authors.entries.size                                  # => 3),
      %(authors[1].as_string                                  # => "Bob"),
      %(authors["main"].as_bool                               # => true),
    ].each { |line| assert_includes README, line }
  end

  def test_the_value_example
    value = Kdl::KdlValue.from("a b")

    assert_equal "\"a b\"", value.to_s
    assert_equal "a b", value.as_string
    assert_equal "#true", Kdl::KdlValue.from(true).to_s
    assert_same Kdl::KdlValue::Null, Kdl::KdlValue.from(nil)
    refute_equal Kdl::KdlValue.from(1.0), Kdl::KdlValue.from(1)
    [
      %(value.to_s                                  # => "\\"a b\\""),
      %(value.as_string                             # => "a b"),
      %(Ferro::Kdl::KdlValue.from(true).to_s        # => "#true"),
      "Ferro::Kdl::KdlValue.from(nil)              # => Ferro::Kdl::KdlValue::Null",
      "Ferro::Kdl::KdlValue.from(1.0) == Ferro::Kdl::KdlValue.from(1) # => false",
    ].each { |line| assert_includes README, line }
  end

  def test_the_identifier_example
    identifier = Kdl::KdlIdentifier.parse("foo")
    identifier.set_value("a b")

    assert_equal "foo", identifier.to_s
    identifier.clear_format

    assert_equal "\"a b\"", identifier.to_s
    [
      "identifier.to_s      # => \"foo\"",
      %(identifier.to_s      # => "\\"a b\\""),
    ].each { |line| assert_includes README, line }
  end

  def test_the_change_example
    document = KdlDocument.parse("package { name my-pkg; edition 2024; }\n")
    document.autoformat

    assert_equal "package {\n    name my-pkg\n    edition 2024\n}\n", document.to_s
    node = Kdl::KdlNode.parse("edition 2024")
    node.set_name("year")
    node.set_ty("number")

    assert_equal "(number)year 2024", node.to_s
    assert_raises(FrozenError) { document.get("package").set_name("pkg") }
    document.get_mut("package") { |package| package.set_name("pkg") }

    assert_equal "pkg {\n    name my-pkg\n    edition 2024\n}\n", document.to_s
    assert_includes README, %(document.get_mut("package") { |package| package.set_name("pkg") })
    assert_includes README, %(document.to_s # => "pkg {\\n    name my-pkg\\n    edition 2024\\n}\\n")
    node.entry_mut(0) do |entry|
      entry.value_mut { Kdl::KdlValue::Integer.new(2026) }
      entry.clear_format
    end

    assert_equal "(number)year 2026", node.to_s
    [
      %(node.to_s # => "(number)year 2026"),
      "entry.value_mut { Ferro::Kdl::KdlValue::Integer.new(2026) }",
      %(document = Ferro::Kdl::KdlDocument.parse("package { name my-pkg; edition 2024; }\\n")),
      %(document.to_s # => "package {\\n    name my-pkg\\n    edition 2024\\n}\\n"),
      %(node.to_s # => "(number)year 2024"),
      %(document.get("package").set_name("pkg") # raises FrozenError),
    ].each { |line| assert_includes README, line }
  end

  def test_the_value_with_no_order_answers_nil_and_false
    nan = Kdl::KdlValue.from(Float::NAN)
    one = Kdl::KdlValue.from(1.0)

    assert_equal nan, nan
    assert_nil nan <=> one
    refute_operator nan, :<, one
  end

  # "Read and write a type": the README's type, read and written back.
  TypedServer = Data.define(:"#0", :"\#@port", :mode)
  TypedConfig = Data.define(:server)

  def test_the_type_example
    mode = [:enum, "Mode", { fast: :unit, safe: :unit }]
    type = [:struct, TypedConfig, { server: [:struct, TypedServer, { "#0": :string, "\#@port": :u16, mode: }] }]
    read = Kdl::De.from_str(type, %(server shop port=8080 { mode "fast"; }))

    assert_equal :fast, read.server.mode
    assert_equal "server shop port=8080{\nmode fast\n}\n", Kdl::Se.to_string(type, read)
    assert_includes README, %(Ferro::Kdl::Se.to_string(type, config) # => "server shop port=8080{\\nmode fast\\n}\\n")
    assert_includes README, "config.server.mode # => :fast"
  end
end
