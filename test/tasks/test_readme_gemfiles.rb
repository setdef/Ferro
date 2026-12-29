# frozen_string_literal: true

require "test_helper"
require_relative "../../tasks/ferro_gems"

# Tests the Gemfile lines each README gives for installing its gem from
# source. Bundler finds only the gemspecs in the folders +glob+ lists, so a
# gem the block names and the glob leaves out stops the install, and so does
# a gem it needs that the block leaves out, since Ferro's gems require each
# other at exact versions.
class TestReadmeGemfiles < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)

  # A +git+ block with a +glob+ of folders: the folders, and the gems on its
  # +gem+ lines.
  BLOCK = %r!^  git "[^"]+", tag: "[^"]+",\n    glob: "gems/\{([^}]+)\}/\*\.gemspec", submodules: true do\n(.*?)^  end$!m

  # Each such block of +ferro_gem+'s README, as sorted short names.
  private def blocks(ferro_gem)
    File.read(File.join(ROOT, ferro_gem.dir, "README.rdoc")).scan(BLOCK).map do |folders, lines|
      [folders.split(",").sort, lines.scan(/^    gem "ferro-([^"]+)"/).flatten.sort]
    end
  end

  def test_each_block_s_glob_lists_the_gem_and_each_gem_it_needs
    found = FERRO_GEMS.to_h { |ferro_gem| [ferro_gem, blocks(ferro_gem)] }.reject { |_, each| each.empty? }

    refute_empty found
    wrong = found.flat_map do |ferro_gem, each|
      needed = ferro_gem.with_needed.map(&:short_name).sort
      each.reject { |folders, gems| folders == needed && gems == needed }
        .map { |folders, gems| "#{ferro_gem.name} needs #{needed}, its glob lists #{folders}, and its gem lines #{gems}" }
    end

    assert_empty wrong
  end
end
