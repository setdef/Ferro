# frozen_string_literal: true

require "fileutils"
require "tmpdir"

# Where the fixtures that the gems' tests compile keep Cargo's intermediate
# output (docs/contributors/design/gate.md, "The fixtures' builds").
#
# The tests of a gem that holds a crate's shared library compile a fixture
# against it, test/fixtures/dependent, with rb-sys, bindgen, and the crates
# below them, which every such fixture compiles alike. So the test processes
# that one rake starts share a folder for that output, and each fixture's
# finished extension still goes into the target folder its test names.
#
# Cargo tells that a file changed by its time, so output kept for the next
# run could stand in for a fixture, or a library, that has changed since.
# The folder lasts only as long as the rake.
module FixtureBuilds
  # The variable Cargo takes its build-dir from, the folder of its
  # intermediate output, whatever --target-dir says.
  VARIABLE = "CARGO_BUILD_BUILD_DIR"

  # The environment that has a test process's Cargo keep its intermediate
  # output in this process's folder, which is made once and deleted when
  # this process exits.
  def self.env
    @folder ||= Dir.mktmpdir("ferro-fixtures").tap { |folder| at_exit { FileUtils.rm_rf(folder) } }
    { VARIABLE => @folder }
  end
end
