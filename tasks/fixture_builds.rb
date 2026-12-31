# frozen_string_literal: true

require "open3"
require "rbconfig"

# Has the fixtures that the gems' tests compile use what the gem's compile has
# built (docs/contributors/design/gate.md, "The fixtures' builds").
#
# The tests of a gem that holds a crate's shared library compile a fixture
# against it, test/fixtures/dependent, from the crates the gem itself is
# compiled from. So Cargo takes the target folder for the fixtures'
# intermediate output too, and each fixture's finished extension still goes
# into the target folder its test names.
module FixtureBuilds
  # The variable Cargo takes its build-dir from, the folder of its
  # intermediate output, whatever --target-dir says.
  BUILD_DIR = "CARGO_BUILD_BUILD_DIR"

  # Prints what a program that make starts has of the variables that rb_sys's
  # Makefile exports.
  PRINT = "puts ENV.filter_map { |name, value| name + %q(=) + value if name.start_with?(%q(RBCONFIG_)) }"

  # The environment for the process that runs the tests of +gem+, whose
  # Makefile, or a needed gem's where this platform builds none for +gem+, the
  # compile has written.
  #
  # rb-sys's build script reads RbConfig from the variables the Makefile
  # exports, and Cargo runs it again, and compiles every crate above rb-sys,
  # when one differs from the last run. So the fixtures get the same ones.
  def self.env(gem)
    { BUILD_DIR => ENV.fetch("CARGO_TARGET_DIR"), **exported(gem.with_needed.reverse.find(&:built_on?)) }
  end

  def self.exported(gem)
    folder = File.join(gem.build_tmp_dir, RUBY_PLATFORM, gem.extension_name, RUBY_VERSION)
    rule = %(ferro-exported:\n\t@"#{RbConfig.ruby}" --disable=gems -e '#{PRINT}'\n)
    output, status = Open3.capture2({ "RUBYOPT" => nil }, "make", "-s", "-f", "Makefile", "-f", "-", "ferro-exported",
      stdin_data: rule, binmode: true, chdir: folder)
    raise "make failed in #{folder}" unless status.success?

    output.lines(chomp: true).to_h { |line| line.split("=", 2) }
  end
  private_class_method :exported
end
