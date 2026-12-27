# frozen_string_literal: true

require "fileutils"
require "json"
require "open3"

# What <tt>cargo metadata</tt> answers about a gem's workspace and the crates
# it locks.
#
# Cargo resolves those crates under the package cache's lock, and waits for
# every other Cargo process that holds it, for as long as other builds keep
# it. A tooling test has a limit on its time, so rake asks before the tests
# start (#save), where the wait is no test's, and a test reads what rake
# saved (#of).
#
# === Example
#
#   CargoMetadata.save(FERRO_GEMS.map(&:dir), "tmp/cargo-metadata")
#   CargoMetadata.of("gems/tao").fetch("packages")
module CargoMetadata
  COMMAND = %w[cargo metadata --format-version 1 --offline --locked].freeze

  # The environment variable that holds the folder of the last #save, which
  # the test processes rake starts inherit.
  VARIABLE = "FERRO_CARGO_METADATA"

  # Writes what Cargo answers about each of +gem_dirs+ into +folder+, which
  # it empties first, so that no earlier run's answer is read.
  def self.save(gem_dirs, folder)
    FileUtils.rm_rf(folder)
    FileUtils.mkdir_p(folder)
    gem_dirs.each { |dir| File.binwrite(path(folder, dir), ask(dir)) }
    ENV[VARIABLE] = File.expand_path(folder)
  end

  # The metadata of the workspace in +gem_dir+: what #save wrote for that
  # folder, or else Cargo's answer now.
  def self.of(gem_dir)
    saved(gem_dir) || JSON.parse(ask(gem_dir))
  end

  def self.saved(gem_dir)
    folder = ENV.fetch(VARIABLE, nil) or return
    file = path(folder, gem_dir)
    return unless File.file?(file)

    metadata = JSON.parse(File.read(file, encoding: Encoding::UTF_8))
    metadata if File.identical?(metadata.fetch("workspace_root"), gem_dir)
  end
  private_class_method :saved

  def self.path(folder, gem_dir)
    File.join(folder, "#{File.basename(File.expand_path(gem_dir))}.json")
  end
  private_class_method :path

  def self.ask(gem_dir)
    output, errors, status = Open3.capture3(*COMMAND, chdir: gem_dir)
    raise "cargo metadata in #{gem_dir}: #{errors}" unless status.success?

    output
  end
  private_class_method :ask
end
