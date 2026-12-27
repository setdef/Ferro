# frozen_string_literal: true

require "test_helper"
require "json"
require "tmpdir"
require_relative "../../tasks/cargo_metadata"

# What CargoMetadata answers, and when it asks Cargo. The fixture depends on
# no crate from a registry, so its Cargo runs in a home of its own.
class TestCargoMetadata < Minitest::Test
  include OwnCargoHome

  def setup
    @root = Dir.mktmpdir("ferro-cargo-metadata")
    use_own_cargo_home(@root)
    @gem = crate("gem", "fixture")
    @saved = File.join(@root, "saved")
    @before = ENV.fetch(CargoMetadata::VARIABLE, nil)
    ENV[CargoMetadata::VARIABLE] = nil
  end

  def teardown
    ENV[CargoMetadata::VARIABLE] = @before
    restore_cargo_home
    FileUtils.rm_rf(@root)
  end

  def test_it_asks_cargo_when_nothing_was_saved
    assert_equal ["fixture"], names(CargoMetadata.of(@gem))
  end

  # The manifest is renamed after the save, so an answer that holds the old
  # name is the saved one, and no Cargo ran to give it.
  def test_it_answers_what_was_saved_without_asking_cargo_again
    CargoMetadata.save([@gem], @saved)
    rename("renamed")

    assert_equal ["fixture"], names(CargoMetadata.of(@gem))
  end

  def test_a_save_drops_what_an_earlier_save_left
    CargoMetadata.save([@gem], @saved)
    CargoMetadata.save([], @saved)
    rename("renamed")

    assert_equal ["renamed"], names(CargoMetadata.of(@gem))
  end

  # A child process inherits the variable, and may work in another checkout,
  # whose gem has the same folder name.
  def test_it_asks_cargo_about_a_workspace_other_than_the_one_saved
    CargoMetadata.save([@gem], @saved)

    assert_equal ["other"], names(CargoMetadata.of(crate("elsewhere/gem", "other")))
  end

  def test_cargo_s_failure_says_the_folder_and_what_cargo_printed
    File.write(File.join(@gem, "Cargo.toml"), "[package\n")

    error = assert_raises(RuntimeError) { CargoMetadata.of(@gem) }
    assert_includes error.message, "cargo metadata in #{@gem}"
    assert_includes error.message, "Cargo.toml"
  end

  private def names(metadata)
    metadata.fetch("packages").map { |package| package.fetch("name") }
  end

  # A crate with no dependency, its lockfile written, in +folder+.
  private def crate(folder, name)
    dir = File.join(@root, folder)
    FileUtils.mkdir_p(File.join(dir, "src"))
    File.write(File.join(dir, "src/lib.rs"), "")
    write_manifest(dir, name)
    assert system("cargo", "generate-lockfile", "--offline", "--quiet", chdir: dir)
    dir
  end

  private def rename(name)
    write_manifest(@gem, name)
    File.write(File.join(@gem, "Cargo.lock"), File.read(File.join(@gem, "Cargo.lock")).sub('"fixture"', "\"#{name}\""))
  end

  private def write_manifest(dir, name)
    File.write(File.join(dir, "Cargo.toml"),
      "[package]\nname = \"#{name}\"\nversion = \"0.1.0\"\nedition = \"2021\"\n\n[workspace]\n")
  end
end
