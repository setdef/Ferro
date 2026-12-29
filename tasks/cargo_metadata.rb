# frozen_string_literal: true

require "json"
require "open3"

# What <tt>cargo metadata</tt> answers about a gem's workspace and the crates
# it locks.
#
# === Example
#
#   CargoMetadata.of("gems/tao").fetch("packages")
module CargoMetadata
  COMMAND = %w[cargo metadata --format-version 1 --offline --locked].freeze

  # The metadata of the workspace in +gem_dir+.
  def self.of(gem_dir)
    output, errors, status = Open3.capture3(*COMMAND, chdir: gem_dir)
    raise "cargo metadata in #{gem_dir}: #{errors}" unless status.success?

    JSON.parse(output)
  end
end
