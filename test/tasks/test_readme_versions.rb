# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

require "test_helper"
require_relative "../../tasks/ferro_gems"

# Tests that each gem's README names its own gem's release tags only at the
# version its version.rb has, which <tt>rake bump:<name></tt> keeps true at
# each release.
class TestReadmeVersions < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)

  FERRO_GEMS.each do |ferro_gem|
    define_method("test_#{ferro_gem.short_name.tr('-', '_')}_readme_names_the_version_it_releases") do
      readme = File.read(File.join(ROOT, ferro_gem.dir, ferro_gem.readme))
      named = readme.scan(ferro_gem.readme_tag).flatten.uniq

      refute_empty named, "#{ferro_gem.dir}/#{ferro_gem.readme} names no #{ferro_gem.tag_prefix}X.Y.Z tag"
      assert_equal [ferro_gem.written_version], named,
        "#{ferro_gem.dir}/#{ferro_gem.readme} must name only #{ferro_gem.tag_prefix}#{ferro_gem.written_version}"
    end
  end
end
