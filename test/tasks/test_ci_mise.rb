# frozen_string_literal: true

require "test_helper"
require "yaml"

# Tests that each of CI's Windows jobs installs, with mise-action, every
# tool whose path mise.toml's [env] reads. mise reads those values even
# where mise.ruby40.toml replaces them, and fails on the path of a tool it
# has not installed.
class TestCiMise < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)

  def test_every_windows_job_installs_the_tools_whose_paths_mise_toml_reads
    read = File.read(File.join(ROOT, "mise.toml")).scan(/tools\["([^"]+)"\]\.path/).flatten.uniq
    jobs = YAML.safe_load_file(File.join(ROOT, ".github/workflows/ci.yml")).fetch("jobs")
    steps = jobs.flat_map { |name, job| job.fetch("steps", []).map { |step| [name, step] } }.select { |_, step|
      step.fetch("uses", "").start_with?("jdx/mise-action") && step.fetch("if", "").include?("runner.os == 'Windows'")
    }

    refute_empty read
    refute_empty steps
    steps.each do |name, step|
      # A tool named inside an expression is installed for some matrix
      # entries only.
      always = step.dig("with", "install_args").gsub(/\$\{\{.*?\}\}/, " ").split

      assert_empty read - always, "#{name} leaves out tools whose paths mise.toml reads"
    end
  end
end
