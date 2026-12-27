# frozen_string_literal: true

require "test_helper"
require "open3"
require "rbconfig"

# A gem's extension task (tasks/ferro_extension_task.rb) in a folder that
# built the gem before. The task runs as rake runs it, with rb_sys's own
# Makefile, on a crate of the test's, and a script stands in for Cargo, so
# that the test chooses what each build leaves in the target folder and how
# old that file is, and compiles nothing.
class TestExtensionTask < Minitest::Test
  include OwnCargoHome

  ROOT = File.expand_path("../..", __dir__)

  # Runs the fixture gem's build step in a rake of its own, in the folder
  # it starts in, and prints the path of the extension it built. ARGV[0]
  # is the script that stands in for Cargo, and each file ARGV names after it
  # is removed once the tasks are defined.
  CHILD = <<~RUBY
    require "rake"
    require "tasks/ferro_extension_task"
    Rake.application.init("rake", [])
    gem = Struct.new(:dir, :crate, :extension_name, :short_name)
      .new("gems/fixture", "ext/ferro_fixture", "ferro_fixture", "fixture")
    FerroExtensionTask.new(gem) do |ext|
      ext.lib_dir = "gems/fixture/lib"
      ext.tmp_dir = "tmp"
    end
    ENV["CARGO"] = %("\#{RbConfig.ruby}" "\#{ARGV.fetch(0)}")
    built = "tmp/\#{RUBY_PLATFORM}/ferro_fixture/\#{RUBY_VERSION}/ferro_fixture.\#{RbConfig::CONFIG["DLEXT"]}"
    ARGV.drop(1).each { |file| File.delete(file) }
    Rake::Task[built].invoke
    print "\\n", built
  RUBY

  # Cargo writes what a build asked for to one path in the target folder,
  # whichever of the builds it keeps there that is, and the file keeps the
  # time it was compiled.
  STAND_IN = <<~RUBY
    require "fileutils"
    require "rbconfig"
    value = -> (flag) { ARGV.index(flag) && ARGV[ARGV.index(flag) + 1] }
    soext = RbConfig::CONFIG["SOEXT"]
    folder = File.join(value.("--target-dir"), value.("--target").to_s, value.("--profile"))
    FileUtils.mkdir_p(folder)
    FileUtils.cp(ENV.fetch("COMPILED"), File.join(folder, "\#{"lib" unless soext == "dll"}ferro_fixture.\#{soext}"),
      preserve: true)
  RUBY

  def setup
    use_own_cargo_home
    @root = Dir.mktmpdir("ferro-extension-task")
    write("cargo.rb", STAND_IN)
    write("gems/fixture/Cargo.toml", "[workspace]\nmembers = [\"ext/ferro_fixture\"]\nresolver = \"2\"\n")
    write("gems/fixture/ext/ferro_fixture/Cargo.toml", <<~TOML)
      [package]
      name = "ferro_fixture"
      version = "0.0.0"
      edition = "2021"

      [lib]
      crate-type = ["cdylib"]
    TOML
    write("gems/fixture/ext/ferro_fixture/src/lib.rs", "")
    write("gems/fixture/ext/ferro_fixture/extconf.rb", <<~RUBY)
      require "mkmf"
      require "rb_sys/mkmf"
      create_rust_makefile("ferro_fixture")
    RUBY
  end

  def teardown
    FileUtils.rm_rf(@root)
    restore_cargo_home
  end

  # As after a checkout moves to a lockfile it had built with before: Cargo
  # compiles nothing and puts its older build back, and the extension has
  # to be that build, to match the libraries the same build left.
  def test_a_build_that_cargo_compiled_before_the_last_one_replaces_the_extension
    older = compiled("compiled first", hours_ago: 2)
    newer = compiled("compiled second", hours_ago: 1)

    build(newer)
    extension = build(older)

    assert_equal "compiled first", File.read(extension)
  end

  # As when a gem's crates are written during a compile, after the tasks
  # listed the files a compile reads, and the crate has lost a file.
  def test_a_source_file_that_a_write_removed_leaves_the_build_to_run
    build(compiled("compiled first", hours_ago: 2))
    write("gems/fixture/vendor/magnus_fixture/src/gone.rs", "")

    extension = build(compiled("compiled second", hours_ago: 1), removing: "gems/fixture/vendor/magnus_fixture/src/gone.rs")

    assert_equal "compiled second", File.read(extension)
  end

  private def write(path, text)
    file = File.join(@root, path)
    FileUtils.mkdir_p(File.dirname(file))
    File.write(file, text)
    file
  end

  private def compiled(text, hours_ago:)
    file = write("compiled/#{hours_ago}", text)
    time = Time.now - (hours_ago * 3600)
    File.utime(time, time, file)
    file
  end

  # Builds the extension in a rake of its own, with +compiled+ as what
  # Cargo leaves in the target folder, and answers the extension's path.
  private def build(compiled, removing: nil)
    env = {
      "COMPILED" => compiled,
      "RB_SYS_CARGO_TARGET_DIR" => File.join(@root, "target"),
      "CARGO_TARGET_DIR" => File.join(@root, "target"),
      "RB_SYS_CARGO_PROFILE" => nil,
      "RB_SYS_CARGO_MANIFEST_DIR" => nil,
      "CARGO_BUILD_TARGET" => nil,
    }
    output, errors, status = Open3.capture3(env, RbConfig.ruby, "-I", ROOT, "-e", CHILD,
      File.join(@root, "cargo.rb"), *removing, chdir: @root)
    assert status.success?, "the child rake failed: #{output}#{errors}"

    File.join(@root, output.lines.last)
  end
end
