# frozen_string_literal: true

require "test_helper"
require "yaml"
require_relative "../../gems/std/ext/ferro_std/toolchain"

# Tests that each of CI's jobs that builds gems for Windows x64 has what
# ferro-std's toolchain.rb asks of a machine there: the standard library of
# Rust's gnullvm target, and llvm-mingw, whose clang links for it
# (gems/std/docs/contributors/design.md, "Windows x64").
class TestCiWindowsToolchain < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)

  # Every job that compiles a gem on a Windows x64 runner.
  JOBS = %w[gate options precompiled].freeze

  def test_each_windows_x64_job_installs_the_standard_library_of_the_gnullvm_target
    JOBS.each do |name|
      targets = steps(name, "dtolnay/rust-toolchain").map { |step| step.dig("with", "targets").to_s }

      refute_empty targets, name
      targets.each do |target|
        assert_includes target, "runner.os == 'Windows'", name
        assert_includes target, "'#{FerroStdToolchain::WINDOWS_X64}'", name
      end
    end
  end

  def test_each_windows_x64_job_installs_llvm_mingw
    JOBS.each do |name|
      windows = steps(name, "jdx/mise-action").select { |step| step.fetch("if").include?("runner.os == 'Windows'") }

      refute_empty windows, name
      windows.each { |step| assert_includes step.dig("with", "install_args"), "http:llvm-mingw", name }
    end
  end

  private def steps(job, action)
    workflow = YAML.safe_load_file(File.join(ROOT, ".github/workflows/ci.yml"))
    workflow.dig("jobs", job, "steps").select { |step| step.fetch("uses", "").start_with?("#{action}@") }
  end
end
