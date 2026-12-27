# frozen_string_literal: true

require "test_helper"
require "json"
require "open3"
require "tmpdir"
require_relative "../../tasks/ferro_gems"
require_relative "../../vendor/patched_crates"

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
    skip "Quarantined as flaky (setdef/Ferro#594): under the pre-push hook's load, its cargo metadata runs, " \
      "which lock the shared package cache as the gate's compiles do, ran past the watchdog's 60 s."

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

  # Cargo runs a build script that doesn't print a rerun-if line again when
  # the newest file time in its package differs from the last run's, and
  # copies of one crate that share a unit need not have the same times: a
  # gem keeps a copy whose files match the source though their times differ
  # (FerroRbSysLibraryCrate#write). With the times of two gems' copies of
  # magnus set apart, Cargo 1.100.1 compiled magnus 4 times in a rake that
  # compiled the two gems with nothing changed, reporting "the precalculated
  # components changed" each time. So each library crate a gem copies,
  # magnus's among them, has no build script or one that tells Cargo what
  # it reads.
  def test_each_library_crate_s_build_script_tells_cargo_what_it_reads
    scripts = FERRO_GEMS.flat_map { |gem| gem.library_crates.keys.filter_map { |folder| build_script(gem, folder) } }

    refute_empty scripts
    silent = scripts.reject { |_path, text| text.match?(/rerun-if-(?:env-)?changed/) }.map(&:first)

    assert_empty silent, "these build scripts don't print a rerun-if line, so Cargo compiles each copy again in turn"
  end

  # The path and text of the build script of the crate in +folder+ of
  # +gem+, as the gem's build sees it: patched where Ferro patches the
  # crate. +nil+ for a crate with none.
  private def build_script(gem, folder)
    crates = PatchedCrates.new(root: ROOT)
    name = crates.names.find { |each| PatchedCrates::Crate.new(root: ROOT, name: each).folder_for(gem.dir) == folder }
    path = "#{gem.dir}/#{folder}/build.rs"
    return (File.file?(File.join(ROOT, path)) ? [path, File.read(File.join(ROOT, path))] : nil) unless name

    Dir.mktmpdir("ferro-shared-target") do |tmp|
      written = File.join(tmp, "crate")
      PatchedCrates::Crate.new(root: ROOT, name:).write(written, "#{written}.partial")
      script = File.join(written, "build.rs")
      [path, File.read(script)] if File.file?(script)
    end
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
