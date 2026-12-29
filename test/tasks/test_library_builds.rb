# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require_relative "../../tasks/ferro_gems"
require_relative "../../tasks/library_builds"

# How LibraryBuilds reads Cargo's trees and compares what two builds give the
# crates below a library, on trees written here.
class TestLibraryBuildsComparison < Minitest::Test
  Gem = Data.define(:short_name, :option_sets)
  OWNER = Gem.new(short_name: "base", option_sets: {})
  USER = Gem.new(short_name: "app", option_sets: { "extra" => ["--features=extra"] })

  private def tree(macro_features, extension: "app")
    <<~TREE
      0|ferro_#{extension} v0.1.0 (/work/gems/#{extension}/ext/ferro_#{extension})|
      1|ferro_base_dylib v0.0.0 (/work/gems/#{extension}/ext/ferro_base_dylib)|
      2|base v1.0.0|std
      3|base-derive v1.0.0 (proc-macro)|
      4|syn v3.0.0|#{macro_features}
      1|other v1.0.0|
      2|syn v3.0.0|#{macro_features} (*)
    TREE
  end

  private def differences(trees)
    LibraryBuilds.differences([OWNER, USER], targets: ["a-target"], ask: lambda do |gem, _target, options|
      trees.fetch([gem.short_name, options])
    end)
  end

  def test_builds_that_give_the_crates_below_a_library_the_same_features_agree
    trees = {
["base", []] => tree("derive", extension: "base"),
["app", []] => tree("derive"),
["app", ["--features=extra"]] => tree("derive"),
}

    assert_empty differences(trees)
  end

  def test_a_feature_one_build_adds_below_a_library_is_named_with_the_build_and_the_library
    trees = {
["base", []] => tree("derive", extension: "base"),
["app", []] => tree("derive"),
["app", ["--features=extra"]] => tree("derive,full"),
}

    assert_equal(
      [
        "app --features=extra on a-target: below ferro_base_dylib, no syn v3.0.0|derive, which ferro-base's build has",
        "app --features=extra on a-target: below ferro_base_dylib, syn v3.0.0|derive,full, which ferro-base's build lacks",
      ],
      differences(trees),
    )
  end
end

# Every gem's build, with each of its option sets, gives the crates below each
# library it uses the features that library's own gem gives them, since Cargo
# hashes them into the names of the symbols a dependent imports
# (docs/contributors/design/repository.md, "Features of a build script's
# crates"). A difference loads no extension on a system whose names differ.
class TestLibraryBuilds < Minitest::Test
  def test_every_gem_builds_the_crates_below_each_library_as_that_librarys_gem_does
    differences = LibraryBuilds.of(FERRO_GEMS)

    assert_empty differences, differences.first(20).join("\n")
  end
end
