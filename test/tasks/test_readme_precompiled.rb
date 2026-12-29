# frozen_string_literal: true

require "test_helper"
require_relative "../../tasks/ferro_gems"

# Tests that a gem's README offers a precompiled gem only where CI builds
# one, since whoever reads that they need no Rust would find out otherwise
# from a failed install.
class TestReadmePrecompiled < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)

  def test_ci_builds_the_precompiled_gem_a_readme_offers
    offered = FERRO_GEMS.select { |gem| File.read(File.join(ROOT, gem.dir, "README.rdoc")).include?("no Rust, and no compiler") }

    assert_equal FERRO_GEMS.reject { |gem| gem.precompiled.empty? }.map(&:name), offered.map(&:name)
  end
end
