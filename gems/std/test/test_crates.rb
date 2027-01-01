# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"
require_relative "../ext/ferro_std/crates"

# Which of the crates that Cargo resolves for a gem are in its compiled
# extension (gems/std/docs/contributors/design.md, "License notices").
class TestCrates < Minitest::Test
  include StdSuite

  MANIFEST = "/gem/ext/ferro_kdl/Cargo.toml"

  # A package as cargo metadata gives one.
  private def package(name, kind: "lib", manifest: "/registry/#{name}/Cargo.toml")
    {
"id" => "#{name}-id",
"name" => name,
"version" => "1.0.0",
"manifest_path" => manifest,
"targets" => [{ "kind" => [kind] }],
}
  end

  # The names of the crates linked by ferro_kdl, where each of +links+ gives a
  # crate the kinds of its dependencies, +nil+ for a normal one.
  private def linked(links, macros: [], left_out: [])
    names = [*links.keys, *links.values.flat_map(&:keys)].uniq
    packages = names.map do |name|
      package(name, kind: macros.include?(name) ? "proc-macro" : "lib",
        manifest: (name == "ferro_kdl") ? MANIFEST : "/registry/#{name}/Cargo.toml")
    end
    nodes = names.map do |name|
      {
"id" => "#{name}-id",
"deps" => links.fetch(name, {}).map { |to, kind| { "pkg" => "#{to}-id", "dep_kinds" => [{ "kind" => kind }] } },
}
    end
    metadata = { "packages" => packages, "resolve" => { "nodes" => nodes } }
    FerroStdCrates.new(metadata, MANIFEST, (names - left_out).map { |name| [name, "1.0.0"] }).linked.map { |each| each["name"] }
  end

  def test_the_extension_links_what_its_dependencies_reach
    assert_equal %w[kdl winnow], linked({ "ferro_kdl" => { "kdl" => nil }, "kdl" => { "winnow" => nil } })
  end

  def test_a_crate_that_two_others_use_is_linked_once
    links = { "ferro_kdl" => { "kdl" => nil, "winnow" => nil }, "kdl" => { "winnow" => nil } }

    assert_equal %w[kdl winnow], linked(links)
  end

  def test_what_only_a_build_script_or_a_test_uses_is_not_linked
    assert_equal %w[kdl], linked({ "ferro_kdl" => { "kdl" => nil, "cc" => "build", "tera" => "dev" } })
  end

  def test_a_macro_and_what_only_it_uses_run_in_the_compiler
    links = { "ferro_kdl" => { "kdl" => nil, "serde_derive" => nil }, "serde_derive" => { "syn" => nil } }

    assert_equal %w[kdl], linked(links, macros: %w[serde_derive])
  end

  def test_a_crate_that_cargo_resolves_and_does_not_compile_is_left_out
    assert_equal %w[url], linked({ "ferro_kdl" => { "url" => nil }, "url" => { "serde" => nil } }, left_out: %w[serde])
  end

  def test_metadata_without_the_extension_is_refused
    error = assert_raises(FerroStdCrates::Failure) { linked({ "kdl" => { "winnow" => nil } }) }

    assert_includes error.message, MANIFEST
  end

  # The fixture's lockfile lists no crate, so Cargo downloads none.
  def test_cargo_answers_for_the_manifest_it_is_given
    manifest = File.join(ROOT, "test", "fixtures", "dependent", "Cargo.toml")

    assert_empty FerroStdCrates.of(manifest, options: %w[--locked --offline]).linked
  end

  def test_what_cargo_cannot_answer_raises_with_the_command
    error = assert_raises(FerroStdCrates::Failure) do
      capture_subprocess_io { FerroStdCrates.of("/no/such/Cargo.toml", target: "x86_64-unknown-linux-gnu") }
    end

    assert_includes error.message, "cargo metadata --manifest-path /no/such/Cargo.toml --locked"
  end
end
