# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

require "test_helper"
require_relative "../../tasks/ferro_gems"

# Tests that each gem's gemspec makes the RDoc a user builds with
# <tt>gem rdoc</tt> open on the gem's README, with its CHANGELOG beside it.
# RubyGems builds a gem's RDoc from its library files and its
# +extra_rdoc_files+ alone, and opens it on the module RDoc names first
# unless +rdoc_options+ says otherwise.
class TestGemspecDocs < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)

  FERRO_GEMS.each do |ferro_gem|
    define_method("test_#{ferro_gem.short_name.tr('-', '_')}_opens_its_rdoc_on_the_readme") do
      spec = Dir.chdir(ROOT) { ferro_gem.spec }
      readme = spec.files.map { |file| File.basename(file) }.find { |file| file.match?(/\AREADME\./) }

      refute_nil readme, "#{ferro_gem.name} ships no README"
      assert_equal ["--main", readme], spec.rdoc_options.each_cons(2).find { |flag, _| flag == "--main" },
        "#{ferro_gem.name}'s rdoc_options must open the RDoc on #{readme}"
    end

    define_method("test_#{ferro_gem.short_name.tr('-', '_')}_lists_its_readme_and_changelog_for_rdoc") do
      spec = Dir.chdir(ROOT) { ferro_gem.spec }
      readme = spec.files.map { |file| File.basename(file) }.find { |file| file.match?(/\AREADME\./) }

      assert_includes spec.extra_rdoc_files, readme
      assert_includes spec.extra_rdoc_files, "CHANGELOG.md"
      assert_empty spec.extra_rdoc_files - spec.files, "#{ferro_gem.name} lists RDoc files it does not ship"
    end

    # A user's RDoc reads the same signatures as the repository's: each
    # but the Native module's once the gem's doc comments are in sig/
    # (doc/contributors/design/gate.md, "Doc comments in sig/"), and none
    # before.
    define_method("test_#{ferro_gem.short_name.tr('-', '_')}_lists_the_signatures_its_rdoc_reads") do
      spec = Dir.chdir(ROOT) { ferro_gem.spec }
      expected = Dir.chdir(ROOT) { ferro_gem.documented_sigs }.map { |path| path.delete_prefix("#{ferro_gem.dir}/") }

      assert_equal expected, spec.extra_rdoc_files.grep(/\.rbs\z/).sort
    end
  end
end
