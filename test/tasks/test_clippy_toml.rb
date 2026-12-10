# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

require "test_helper"

# Tests that every extension crate's clippy.toml refuses magnus's BoxValue
# (docs/contributors/design/gate.md, "Ruby objects on the heap"). Clippy
# matches a path by the item it resolves to, so these two entries refuse the
# type and its constructor however a file imports or renames them. Clippy
# takes minutes to compile a gem, so this test reads the files; the effect of
# the entries was checked by linting a use of BoxValue in a gem, which Clippy
# refused.
class TestClippyToml < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)

  def test_every_extension_crate_has_a_clippy_toml_beside_its_cargo_toml
    crates = Tracked.files(ROOT, "gems/*/ext/*/Cargo.toml")

    refute_empty crates
    assert_equal crates.map { |path| File.join(File.dirname(path), "clippy.toml") }.sort,
      Tracked.files(ROOT, "gems/*/ext/*/clippy.toml")
  end

  def test_every_clippy_toml_refuses_the_type_and_its_constructor
    Tracked.files(ROOT, "gems/*/ext/*/clippy.toml").each do |config|
      toml = File.read(File.join(ROOT, config))

      assert_match(/^disallowed-types = \[$.*?path = "magnus::value::BoxValue", reason = "[^"]+"/m, toml, config)
      assert_match(/^disallowed-methods = \[$.*?path = "magnus::value::BoxValue::new", reason = "[^"]+".*?^\]/m, toml,
        config)
    end
  end
end
