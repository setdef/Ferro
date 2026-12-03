# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

require "test_helper"
require_relative "../../tasks/ferro_gems"
require_relative "../../tasks/gem_version"

# Tests that each gem's README names its own gem's release tags and gem
# files only at the version its version.rb has, which the record command
# (tasks/version_files.rb) keeps true at each release.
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

    define_method("test_#{ferro_gem.short_name.tr('-', '_')}_readme_names_its_gem_files_at_the_version_it_releases") do
      readme = File.read(File.join(ROOT, ferro_gem.dir, ferro_gem.readme))
      named = readme.scan(ferro_gem.readme_gem_file).flatten.uniq

      assert_empty named - [GemVersion.parse(ferro_gem.written_version).rubygems],
        "#{ferro_gem.dir}/#{ferro_gem.readme} must name #{ferro_gem.name}-#{GemVersion.parse(ferro_gem.written_version).rubygems}, " \
          "with or without a platform suffix, and no other version of the gem's file"
    end
  end

  def test_a_gem_file_name_is_matched_with_or_without_a_platform_suffix_and_for_its_own_gem_only
    ferro_gem = FERRO_GEMS.first
    text = "#{ferro_gem.name}-0.1.0.gem #{ferro_gem.name}-1.0.0.pre.beta.1-x86_64-linux-gnu.gem " \
      "#{ferro_gem.name}-extra-2.0.0.gem other-#{ferro_gem.name}-3.0.0.gem #{ferro_gem.tag_prefix}4.0.0"

    assert_equal [["0.1.0"], ["1.0.0.pre.beta.1"]], text.scan(ferro_gem.readme_gem_file)
  end
end
