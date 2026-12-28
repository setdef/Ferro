# frozen_string_literal: true

require "test_helper"
require "open3"
require "rbconfig"
require "tmpdir"
require_relative "../../tasks/fixture_builds"

# Tests that the fixtures the gems' tests compile share Cargo's
# intermediate output within one rake run and never between two
# (docs/contributors/design/gate.md, "The fixtures' builds").
class TestFixtureBuilds < Minitest::Test
  include OwnCargoHome

  SCRIPT = File.expand_path("../../tasks/fixture_builds.rb", __dir__)

  def setup
    @root = Dir.mktmpdir("fixture_builds")
    use_own_cargo_home
  end

  def teardown
    restore_cargo_home
    FileUtils.remove_entry(@root)
  end

  # What a process that asks for the folder twice, as a rake that runs two
  # gems' tests does, and writes in it, answers each time.
  private def folders_of_a_process
    script = <<~'RUBY'
      require ARGV.fetch(0)
      folders = Array.new(2) { FixtureBuilds.env.fetch("CARGO_BUILD_BUILD_DIR") }
      File.write(File.join(folders.first, "output"), "")
      print folders.join("\n")
    RUBY
    output, status = Open3.capture2e(RbConfig.ruby, "-e", script, SCRIPT)
    assert_predicate status, :success?, output
    output.split("\n")
  end

  # Cargo tells a changed file by its time, so output kept from a run before
  # could stand in for a fixture whose source has changed since.
  def test_a_process_has_one_folder_which_no_other_has_and_none_outlives_its_process
    first = folders_of_a_process
    second = folders_of_a_process

    assert_equal 1, first.uniq.size
    assert_equal 1, second.uniq.size
    refute_equal first, second
    [*first, *second].each { |folder| refute_path_exists folder }
  end

  # A gem's fixture, as test/fixtures/dependent is: a workspace of its own,
  # with the names every gem's fixture has, on a library crate of the gem's.
  private def write_fixture(gem, answer)
    { "library" => "", "fixture" => "[workspace]\n[dependencies]\n#{gem}_dylib = { path = \"../library\" }\n" }.each do |crate, rest|
      FileUtils.mkdir_p(File.join(@root, gem, crate, "src"))
      name = (crate == "library") ? "#{gem}_dylib" : "dependent"
      File.write(File.join(@root, gem, crate, "Cargo.toml"), <<~TOML)
        [package]
        name = "#{name}"
        version = "0.1.0"
        edition = "2021"
        #{rest}
      TOML
    end
    File.write(File.join(@root, gem, "library/src/lib.rs"), "pub fn answer() -> &'static str { \"#{answer}\" }\n")
    File.write(File.join(@root, gem, "fixture/src/main.rs"), "fn main() { print!(\"{}\", #{gem}_dylib::answer()); }\n")
  end

  # Builds +gem+'s fixture into a target folder of its own, as its tests
  # do, with Cargo's intermediate output in +shared+, and answers what the
  # built program prints.
  private def built(gem, shared)
    target = File.join(@root, "target-#{gem}")
    output, status = Open3.capture2e({ "CARGO_BUILD_BUILD_DIR" => shared, "CARGO_TARGET_DIR" => nil }, "cargo", "build",
      "--offline", "--manifest-path", File.join(@root, gem, "fixture/Cargo.toml"), "--target-dir", target)
    assert_predicate status, :success?, output
    Open3.capture2(File.join(target, "debug", "dependent#{RbConfig::CONFIG['EXEEXT']}")).first
  end

  # Every gem's fixture is a crate named dependent, so their output meets
  # in the folder.
  def test_two_gems_fixtures_that_share_the_folder_each_get_their_own_gem_s_library
    write_fixture("one", "first")
    write_fixture("two", "second")
    shared = File.join(@root, "shared")

    assert_equal %w[first second first], %w[one two one].map { |gem| built(gem, shared) }
  end
end
