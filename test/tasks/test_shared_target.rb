# frozen_string_literal: true

require "test_helper"
require "json"
require "open3"
require_relative "../../tasks/ferro_gems"

# Every gem compiles into one target directory (the Rakefile), and Cargo
# names a unit there by a hash that takes a path package's path relative
# to its workspace root (Cargo 1.99 SourceId::stable_hash). Two gems with a
# path package at the same relative path, as each gem's patched magnus
# once was at vendor/magnus, then share one unit: each gem's compile
# fingerprinted it by its copy's file times, so the next gem's found it
# stale, and a whole rake compile with nothing changed rebuilt magnus and
# five gems' crates (docs/contributors/design/repository.md, "A crate
# patched in vendor/").
#
# A library crate that a gem copies from a gem it needs is the exception
# (FerroGem#library_crates): each copy keeps the files and their times of
# the one it was copied from, so every gem that holds the crate at that
# path finds the unit fresh, and magnus's copy has to be at the path it has
# in ferro-magnus (gems/magnus/docs/contributors/design.md, "magnus's
# path").
class TestSharedTarget < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)

  def test_no_two_gems_have_a_path_package_at_the_same_relative_path
    owners = Hash.new { |hash, path| hash[path] = [] }
    FERRO_GEMS.each do |gem|
      copies = gem.needed_library_crates.map { |_, _, folder| folder }
      path_packages(File.join(ROOT, gem.dir)).each do |path|
        owners[path] << gem.name unless copies.any? { |folder| path == folder || path.start_with?("#{folder}/") }
      end
    end

    refute_empty owners
    shared = owners.select { |_path, gems| gems.size > 1 }

    assert_empty shared, "path packages that gems share a unit of in target/: #{shared.inspect}"
  end

  # The path of each path package in the gem's workspace, relative to the
  # workspace root, as Cargo hashes it.
  private def path_packages(dir)
    output, errors, status = Open3.capture3("cargo", "metadata", "--format-version", "1", "--offline", "--locked",
      chdir: dir)
    assert status.success?, "cargo metadata in #{dir}: #{errors}"
    metadata = JSON.parse(output)
    root = Pathname(metadata.fetch("workspace_root"))
    metadata.fetch("packages").select { |package| package["source"].nil? }.map do |package|
      Pathname(package.fetch("manifest_path")).dirname.relative_path_from(root).to_s
    end
  end
end
