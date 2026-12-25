# frozen_string_literal: true

require "test_helper"
require_relative "../../tasks/ruby_objects_on_heap"

# Tests that every extension crate's clippy.toml refuses magnus's BoxValue
# (docs/contributors/design/gate.md, "Ruby objects on the heap"). Clippy
# matches a path by the item it resolves to, so these two entries refuse the
# type and its constructor however a file imports or renames them. Clippy
# takes minutes to compile a gem, so this test reads the files; the effect of
# the entries was checked by linting a use of BoxValue in a gem, which Clippy
# refused. A gem whose Cargo.lock locks no magnus, as ferro-rb_sys's, has
# no BoxValue for its crates to use, and its clippy.toml names none.
class TestClippyToml < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)

  def test_every_extension_crate_has_a_clippy_toml_beside_its_cargo_toml
    crates = Tracked.files(ROOT, "gems/*/ext/*/Cargo.toml")

    refute_empty crates
    assert_equal crates.map { |path| File.join(File.dirname(path), "clippy.toml") }.sort,
      Tracked.files(ROOT, "gems/*/ext/*/clippy.toml")
  end

  def test_every_clippy_toml_refuses_the_type_and_its_constructor
    configs = Tracked.files(ROOT, "gems/*/ext/*/clippy.toml").select do |config|
      RubyObjectsOnHeap.takes_magnus?(File.join(ROOT, config.split("/").first(2).join("/")))
    end

    refute_empty configs
    configs.each do |config|
      toml = File.read(File.join(ROOT, config))

      assert_match(/^disallowed-types = \[$.*?path = "magnus::value::BoxValue", reason = "[^"]+"/m, toml, config)
      assert_match(/^disallowed-methods = \[$.*?path = "magnus::value::BoxValue::new", reason = "[^"]+".*?^\]/m, toml,
        config)
    end
  end
end
