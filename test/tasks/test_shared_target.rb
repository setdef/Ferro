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
# A gem whose extension links another gem's shared library holds a copy of
# that gem's crates at their paths there (FerroGem#shared), which must share
# a unit, since the library's symbols are named for that path
# (gems/runtime/docs/contributors/design.md, "A gem that links the
# library"). The copy keeps each file's time, so neither gem finds it stale.
class TestSharedTarget < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)

  def test_no_two_gems_have_a_path_package_at_the_same_relative_path_but_a_shared_one
    owners = Hash.new { |hash, path| hash[path] = [] }
    FERRO_GEMS.each do |gem|
      path_packages(File.join(ROOT, gem.dir)).each { |path| owners[path] << gem }
    end

    refute_empty owners
    shared = owners.select { |path, gems| gems.size > 1 && !shared_by_one?(path, gems) }

    assert_empty shared.transform_values { |gems| gems.map(&:name) }, "path packages that gems share a unit of in target/"
  end

  def test_a_gem_that_links_the_runtime_shares_its_crates
    owners = path_packages(File.join(ROOT, "gems/url"))

    assert_includes owners, "ext/ferro_runtime_core"
    assert_includes owners, "vendor/magnus_runtime"
  end

  # Whether +path+ is a shared folder of one of +gems+ that each of the
  # others takes from it.
  private def shared_by_one?(path, gems)
    owner = gems.find { |gem| gem.shared.any? { |folder| path == folder || path.start_with?("#{folder}/") } }
    owner && (gems - [owner]).all? { |gem| gem.takes.key?(owner.name) }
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
