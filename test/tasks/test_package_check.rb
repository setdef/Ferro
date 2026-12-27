# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require_relative "../../tasks/ferro_gems"
require_relative "../../tasks/package_check"

# Tests the packaging gate against throwaway gems in their own git
# repository, built and loaded with the real gem, git, and cargo commands.
class TestPackageCheck < Minitest::Test
  include OwnCargoHome

  def setup
    @root = Dir.mktmpdir("package_check")
    use_own_cargo_home
    write("fixture/fixture.gemspec", gemspec("fixture"))
    write("fixture/lib/fixture.rb", %(require_relative "fixture/part"\n))
    write("fixture/lib/fixture/part.rb", "module Fixture; PART = 42; end\n")
    # Compiled extensions are ignored as the repository ignores them: .bundle
    # on macOS, .so on Linux and Windows.
    write(".gitignore", "*.bundle\n*.so\n*.dll\n*.dylib\nsecret.rb\ngenerated.txt\ntarget/\nCargo.lock.tmp\n")
    # No template: git's sample hooks and info files are about twenty
    # files each test would create and teardown delete, on a disk the
    # gate's other checks may be writing to.
    git("init", "--quiet", "--template=")
    git("add", ".")
    @out = StringIO.new
  end

  def teardown
    restore_cargo_home
    FileUtils.remove_entry(@root)
  end

  private def gemspec(name, dependencies: [], extra: [])
    <<~RUBY
      Gem::Specification.new do |spec|
        spec.name = #{name.dump}
        spec.version = "0.0.1"
        spec.summary = "Fixture"
        spec.authors = ["Fixture"]
        spec.license = "MIT"
        spec.homepage = "https://example.com"
        spec.required_ruby_version = ">= 4.0"
        spec.files = IO.popen(%w[git ls-files -z -- lib ext Cargo.toml Cargo.lock LICENSES], chdir: __dir__, &:read)
          .split("\\x0") + #{extra.inspect}
        #{dependencies.map { |dep| "spec.add_dependency #{Array(dep).map(&:dump).join(', ')}" }.join("\n  ")}
      end
    RUBY
  end

  # The fixtures' Cargo commands wait for no other process's, which they
  # would in a CARGO_HOME the gate's other Cargo commands share, nor for the
  # disk, which they would in a home there, since the tooling's tests keep
  # their temporary folder in memory (OwnCargoHome, MemoryTmpdir).
  def test_cargo_runs_in_a_home_of_the_fixture_s_own_in_the_temporary_folder
    assert_equal Dir.tmpdir, File.dirname(ENV.fetch("CARGO_HOME"))
  end

  private def write(path, content)
    FileUtils.mkdir_p(File.dirname(File.join(@root, path)))
    File.write(File.join(@root, path), content)
  end

  private def git(*)
    system("git", *, chdir: @root, exception: true)
  end

  private def target(name: "fixture", smoke: %(require "fixture"\nputs Fixture::PART\n), packaged: ["lib"],
    generated: [], crate: nil, extension: nil, reuse: false, rebuild: false, option_sets: {}
  )
    PackageCheck::Target.new(name:, dir: name, packaged:, generated:, crate:, extension:, smoke:, reuse:, rebuild:,
      option_sets:)
  end

  private def signed(name, signatures, dependencies: [])
    signatures.each { |file, rbs| write("#{name}/sig/#{file}", rbs) }
    write("#{name}/#{name}.gemspec", gemspec(name, dependencies:, extra: signatures.keys.map { |file| "sig/#{file}" }))
  end

  NAMES_NEEDED = "module Fixture\n  def self.needed: () -> singleton(Needed)\nend\n"

  # A gem +needed+, whose signatures name IPAddr, and the fixture gem, which
  # declares it and ships +signatures+.
  private def signed_needing_gem(signatures)
    write("needed/lib/needed.rb", "module Needed; end\n")
    signed("needed", {
      "needed.rbs" => "module Needed\n  def self.address: () -> IPAddr\nend\n",
      "manifest.yaml" => "dependencies:\n  - name: ipaddr\n",
    })
    signed("fixture", signatures, dependencies: ["needed"])
    git("add", ".")
  end

  private def needed_and_fixture
    [target(name: "needed", packaged: %w[lib sig], smoke: %(require "needed"\nputs "needed"\n)), target(packaged: %w[lib sig])]
  end

  private def check(*gems, env: {})
    PackageCheck.new(root: @root, gems: gems.empty? ? [target] : gems, out: @out, env:).fast
  end

  def test_run_returns_only_stdout_so_stderr_noise_cannot_break_parsing
    script = %($stderr.puts "Blocking waiting for file lock on package cache"; puts '{"ok":true}')

    output = PackageCheck.new(root: @root, gems: [], out: @out).__send__(:run!, {}, RbConfig.ruby, "-e", script, chdir: @root)

    assert_equal({ "ok" => true }, JSON.parse(output))
  end

  def test_run_failure_reports_stdout_and_stderr
    script = %(puts "from stdout"; $stderr.puts "from stderr"; exit 1)

    error = assert_raises(PackageCheck::Failure) do
      PackageCheck.new(root: @root, gems: [], out: @out).__send__(:run!, {}, RbConfig.ruby, "-e", script, chdir: @root)
    end

    assert_includes error.message, "from stdout"
    assert_includes error.message, "from stderr"
  end

  def test_a_complete_package_passes_and_runs_its_smoke_script
    check

    assert_includes @out.string, "✅ fixture: 42"
  end

  # Full mode installs a gem once with no options, then once per option set
  # with the set's arguments after --, each into a GEM_HOME of its own, and
  # each smoke script learns from FERRO_OPTIONS which build it runs
  # (docs/contributors/design/cargo-features.md).
  def test_full_mode_installs_each_option_set_and_names_it_to_the_smoke_script
    smoke = %(require "fixture"\nputs [Fixture::PART, ENV.fetch("FERRO_OPTIONS", "default"), Gem.dir].join(" "))
    sets = { "fixture:big" => %w[--features=big], "fixture:small" => %w[--no-default-features] }
    gem = PackageCheck::Target.new(name: "fixture", dir: "fixture", packaged: ["lib"], generated: [], crate: nil,
      extension: nil, smoke:, reuse: false, option_sets: sets)

    PackageCheck.new(root: @root, gems: [gem], out: @out).full

    assert_match(%r{✅ fixture: 42 default \S+/gems$}, @out.string)
    assert_includes @out.string, "Installing fixture.gem -- --features=big (fixture:big)..."
    assert_match(%r{✅ fixture: 42 fixture:big \S+/options/fixture-big$}, @out.string)
    assert_match(%r{✅ fixture: 42 fixture:small \S+/options/fixture-small$}, @out.string)
  end

  # RubyGems deletes GEM_PATH before it builds a gem's extension, so a gem
  # the extension loads, rb_sys, is found only in GEM_HOME or Ruby's own gem
  # folder. Where bin/setup puts the bundle, in vendor/bundle, it is in
  # neither, and a full install failed with "cannot load such file --
  # rb_sys/mkmf". The fixture's extension loads a gem installed in a folder
  # of its own, not in Ruby's.
  def test_full_mode_installs_a_dependency_the_extension_loads_from_a_folder_outside_ruby_s_own
    dependency_home = Dir.mktmpdir("dependency_home")
    install_dependency(dependency_home, "needed")
    write("fixture/fixture.gemspec", gemspec("fixture", dependencies: ["needed"]).sub(
      "spec.required_ruby_version", %(spec.extensions = ["ext/extconf.rb"]\n  spec.required_ruby_version)
    ))
    write("fixture/ext/extconf.rb", <<~RUBY)
      require "needed"
      File.write("Makefile", "all:\\n\\t@echo built\\nclean:\\n\\t@echo cleaned\\ninstall:\\n\\t@echo installed\\n")
    RUBY
    git("add", ".")

    output = full_without_bundler(dependency_home)

    assert_includes output, "✅ fixture: 42"
  ensure
    FileUtils.remove_entry(dependency_home)
  end

  # Runs PackageCheck#full on the fixture in a Ruby of its own, whose only gem
  # folders are Ruby's and +dependency_home+, as a Ruby with its gems
  # installed has them. Under Bundler, which this test run has, a gem
  # folder outside the bundle is not seen. Returns what it printed.
  private def full_without_bundler(dependency_home)
    script = <<~RUBY
      require "package_check"
      smoke = %(require "needed"\nrequire "fixture"\nputs Fixture::PART\n)
      gem = PackageCheck::Target.new(name: "fixture", dir: "fixture", packaged: %w[lib ext], generated: [], crate: nil,
        extension: nil, smoke:, reuse: false)
      PackageCheck.new(root: ARGV.fetch(0), gems: [gem]).full
    RUBY
    env = PackageCheck::UNBUNDLED.merge("GEM_HOME" => nil,
      "GEM_PATH" => [dependency_home, Gem.default_dir].join(File::PATH_SEPARATOR))
    output, status = Open3.capture2e(env, Gem.ruby, "-I", File.expand_path("../../tasks", __dir__), "-e", script, @root)

    assert_predicate status, :success?, output
    output
  end

  # Builds a gem that provides +name+ and installs it, with its cached .gem
  # file, into the gem folder +home+.
  private def install_dependency(home, name)
    Dir.mktmpdir("dependency_source") do |source|
      FileUtils.mkdir_p(File.join(source, "lib"))
      File.write(File.join(source, "lib", "#{name}.rb"), "module Needed; end\n")
      spec = Gem::Specification.new do |dependency|
        dependency.name = name
        dependency.version = "0.0.1"
        dependency.summary = "Fixture"
        dependency.authors = ["Fixture"]
        dependency.files = ["lib/#{name}.rb"]
      end
      file = Dir.chdir(source) { Gem::Package.build(spec, true) }
      Gem::Installer.at(File.join(source, file), install_dir: home, ignore_dependencies: true, force: true).install
    end
  end

  def test_a_gem_build_warning_fails
    write("fixture/fixture.gemspec", gemspec("fixture").sub(%(spec.license = "MIT"), %(spec.license = "Not-A-License")))

    error = assert_raises(PackageCheck::Failure) { check }

    assert_includes error.message, "fixture: gem build warned"
  end

  def test_an_untracked_file_the_repository_loads_fails
    write("fixture/lib/fixture/new_part.rb", "module Fixture; NEW = 1; end\n")

    error = assert_raises(PackageCheck::Failure) { check }

    assert_includes error.message, "lacks files the repository loads"
    assert_includes error.message, "lib/fixture/new_part.rb"
  end

  def test_a_development_file_in_the_package_fails
    write("fixture/lib/notes.md", "draft\n")
    git("add", ".")

    error = assert_raises(PackageCheck::Failure) { check(target(packaged: ["lib/fixture.rb", "lib/fixture"])) }

    assert_includes error.message, "ships development files"
    assert_includes error.message, "lib/notes.md"
  end

  def test_a_generated_file_the_gemspec_forgets_fails
    write("fixture/lib/generated.txt", "made by a task\n")

    error = assert_raises(PackageCheck::Failure) { check(target(generated: ["lib/*.txt"])) }

    assert_includes error.message, "lib/generated.txt"
  end

  # Ruby reads a script given with -e in the locale's encoding, and on
  # Windows the command line passes through its code page, so a smoke
  # script's "ü" would reach Ruby mangled. A script file is UTF-8
  # wherever it runs, whatever the locale.
  def test_a_smoke_script_is_utf_8_whatever_the_locale
    locale = %w[LC_ALL LANG].to_h { |name| [name, ENV.fetch(name, nil)] }
    ENV.update("LC_ALL" => "C", "LANG" => "C")
    check(target(smoke: %(puts "ü".encoding, "ü".bytesize)))

    assert_includes @out.string, "✅ fixture: UTF-8\n2"
  ensure
    ENV.update(locale) if locale
  end

  def test_a_generated_file_the_gemspec_adds_passes
    write("fixture/lib/generated.txt", "made by a task\n")
    write("fixture/fixture.gemspec", gemspec("fixture", extra: ["lib/generated.txt"]))

    check(target(generated: ["lib/*.txt"], smoke: %(puts File.read(File.join(ARGV[0], "lib/generated.txt")))))

    assert_includes @out.string, "made by a task"
  end

  # A patched crate, as vendor/patched_crates.rb writes it, is a folder of
  # files, dotfiles among them.
  def test_a_generated_folder_the_gemspec_adds_with_its_dotfiles_passes
    write("fixture/lib/made/.hidden", "dot\n")
    write("fixture/lib/made/sub/inner.txt", "inner\n")
    write(".gitignore", "*.bundle\n*.so\n*.dll\n/fixture/lib/made/\n")
    added = ["lib/made/.hidden", "lib/made/sub/inner.txt"]
    write("fixture/fixture.gemspec", gemspec("fixture", extra: added))

    check(target(generated: ["lib/made/**/*"]))

    assert_includes @out.string, "none missing"
  end

  def test_a_require_of_a_file_the_package_lacks_fails
    write("fixture/lib/fixture/extra.rb", %(require_relative "secret"\n))
    write("fixture/lib/fixture/secret.rb", "SECRET = 1\n")
    git("add", ".")

    error = assert_raises(PackageCheck::Failure) { check }

    assert_includes error.message, "cannot load such file"
  end

  # A user's RBS reads a gem's whole sig/, whichever build the gem is, so a
  # method that two of its files declare stops the load.
  def test_a_package_whose_signatures_declare_a_method_twice_fails
    declaration = "module Fixture\n  def self.part: () -> Integer\nend\n"
    signed("fixture", { "default.rbs" => declaration, "feature.rbs" => declaration })
    git("add", ".")

    error = assert_raises(PackageCheck::Failure) { check(target(packaged: %w[lib sig])) }

    assert_includes error.message, "duplicated definitions"
  end

  # A user's <tt>rbs -r</tt> names the gem alone, so RBS loads only the
  # libraries and gems that the package's sig/manifest.yaml lists.
  def test_a_package_whose_signatures_name_an_unlisted_library_fails
    signed("fixture", { "fixture.rbs" => "module Fixture\n  def self.address: () -> IPAddr\nend\n" })
    git("add", ".")

    error = assert_raises(PackageCheck::Failure) { check(target(packaged: %w[lib sig])) }

    assert_includes error.message, "Could not find ::IPAddr"
  end

  def test_a_package_s_signatures_load_with_what_its_manifest_and_those_of_its_gems_list
    signed_needing_gem("fixture.rbs" => NAMES_NEEDED, "manifest.yaml" => "dependencies:\n  - name: needed\n")

    check(*needed_and_fixture)

    assert_includes @out.string, "✅ fixture: RBS loads every signature the package ships"
  end

  # RBS does not follow a gemspec's dependencies when it loads a gem.
  def test_a_package_whose_manifest_leaves_out_a_gem_its_signatures_name_fails
    signed_needing_gem("fixture.rbs" => NAMES_NEEDED)

    error = assert_raises(PackageCheck::Failure) { check(*needed_and_fixture) }

    assert_includes error.message, "Could not find ::Needed"
  end

  def test_a_failing_smoke_script_fails
    error = assert_raises(PackageCheck::Failure) { check(target(smoke: %(require "fixture"\nabort "broken"\n))) }

    assert_includes error.message, "broken"
  end

  def test_the_smoke_script_cannot_see_the_repository
    smoke = %(require "fixture"\nrequire #{File.join(@root, 'fixture/lib/fixture/part.rb').dump}\n)

    error = assert_raises(PackageCheck::Failure) { check(target(smoke:)) }

    assert_includes error.message, "loaded from the repository instead of the package"
  end

  def test_a_gem_activated_without_being_declared_fails
    error = assert_raises(PackageCheck::Failure) { check(target(smoke: %(require "logger"\nputs Logger))) }

    assert_includes error.message, "fixture loaded logger, which it does not declare"
  end

  def test_a_declared_gem_may_be_activated
    write("fixture/fixture.gemspec", gemspec("fixture", dependencies: ["logger"]))

    check(target(smoke: %(require "logger"\nputs Logger)))

    assert_includes @out.string, "✅ fixture: Logger"
  end

  def test_a_gem_sees_only_the_gems_it_declares
    write("other/other.gemspec", gemspec("other"))
    write("other/lib/other.rb", %(require "fixture"\n))
    git("add", ".")
    other = target(name: "other", smoke: %(require "other"\nputs Fixture::PART\n))

    error = assert_raises(PackageCheck::Failure) { check(target, other) }

    assert_includes error.message, "cannot load such file -- fixture"
  end

  def test_a_gem_sees_the_gems_it_declares
    write("other/other.gemspec", gemspec("other", dependencies: ["fixture"]))
    write("other/lib/other.rb", %(require "fixture"\n))
    git("add", ".")

    check(target, target(name: "other", smoke: %(require "other"\nputs Fixture::PART\n)))

    assert_includes @out.string, "✅ other: 42"
  end

  # The gems' smoke scripts run at once: each waits for the other's mark,
  # which it could not see if the gems ran one after another. What each
  # printed still comes in the gems' order.
  def test_the_gems_are_checked_at_once_and_reported_in_order
    write("other/other.gemspec", gemspec("other"))
    write("other/lib/other.rb", "module Other; end\n")
    git("add", ".")
    marks = Dir.mktmpdir("marks")
    meet = lambda do |mine, theirs|
      <<~RUBY
        File.write(#{File.join(marks, mine).dump}, "")
        deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 30
        sleep 0.05 until File.exist?(#{File.join(marks, theirs).dump}) || Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
        puts File.exist?(#{File.join(marks, theirs).dump}) ? "met #{theirs}" : "alone"
      RUBY
    end

    check(target(smoke: meet.call("fixture", "other")), target(name: "other", smoke: meet.call("other", "fixture")))

    assert_match(/✅ fixture: met other.*✅ other: met fixture/m, @out.string)
  ensure
    FileUtils.remove_entry(marks) if marks
  end

  def test_the_compiled_extension_is_copied_into_the_package
    write("fixture/lib/fixture/native.#{RbConfig::CONFIG['DLEXT']}", "compiled\n")
    smoke = %(puts File.read(File.join(ARGV[0], "lib/fixture/native.#{RbConfig::CONFIG['DLEXT']}")))

    check(target(extension: "lib/fixture/native", smoke:))

    assert_includes @out.string, "✅ fixture: compiled"
  end

  # A build can put the shared libraries its extension links beside it,
  # where the extension loads them from, so they are copied with it.
  def test_the_shared_libraries_beside_the_extension_are_copied_with_it
    dlext = RbConfig::CONFIG["DLEXT"]
    write("fixture/lib/fixture/native.#{dlext}", "compiled\n")
    write("fixture/lib/fixture/libcore.dylib", "core\n")
    write("fixture/lib/fixture/std-0123.dll", "std\n")
    smoke = %(puts %w[libcore.dylib std-0123.dll].map { |name| File.read(File.join(ARGV[0], "lib/fixture", name)).strip }.join(" "))

    check(target(extension: "lib/fixture/native", smoke:))

    assert_includes @out.string, "✅ fixture: core std"
  end

  # A gem whose repository build has test hooks is compiled again from its
  # package, with no extconf.rb options, as RubyGems compiles it, so the
  # check never loads the repository's build. The fixture's extconf.rb
  # writes a Makefile whose build records the options it was given.
  def test_a_rebuilt_extension_compiles_from_the_package_without_options
    skip "make is not installed" unless system("make", "--version", out: File::NULL, err: File::NULL)

    smoke = rebuilt_fixture

    check(target(packaged: %w[lib ext], extension: "lib/fixture/native", smoke:, rebuild: true))

    assert_includes @out.string, "✅ fixture: the extension compiles from the package"
    assert_includes @out.string, "✅ fixture: rebuilt with []"
  end

  # A rebuild leaves the shared libraries the extension links beside it in
  # the build folder, where the Makefile of a gem that carries one copies
  # them, so they are copied with the rebuilt extension.
  def test_a_rebuilt_extension_comes_with_the_shared_libraries_make_put_beside_it
    skip "make is not installed" unless system("make", "--version", out: File::NULL, err: File::NULL)

    rebuilt_fixture
    write("fixture/ext/fixture/extconf.rb", <<~RUBY)
      File.write("libcore.so", "core\n")
      File.write("Makefile", "all:\n\ttouch native.#{RbConfig::CONFIG['DLEXT']}\n")
    RUBY
    git("add", ".")
    smoke = %(puts File.read(File.join(ARGV[0], "lib/fixture/libcore.so")))

    check(target(packaged: %w[lib ext], extension: "lib/fixture/native", smoke:, rebuild: true))

    assert_includes @out.string, "✅ fixture: core"
  end

  # An option set that FERRO_OPTIONS chooses is built as an installer
  # choosing it builds it: the rebuild gives extconf.rb the set's arguments,
  # as <tt>gem install -- --features=big</tt> does, so the smoke script that
  # reads FERRO_OPTIONS finds the build it expects. A set of another gem
  # gives it nothing.
  def test_a_rebuilt_extension_compiles_with_the_option_set_the_environment_chooses
    skip "make is not installed" unless system("make", "--version", out: File::NULL, err: File::NULL)

    smoke = rebuilt_fixture
    sets = { "fixture:big" => %w[--features=big], "fixture:small" => %w[--no-default-features] }

    check(target(packaged: %w[lib ext], extension: "lib/fixture/native", smoke:, rebuild: true, option_sets: sets),
      env: { "FERRO_OPTIONS" => "other:wide,fixture:big" })

    assert_includes @out.string, '✅ fixture: rebuilt with ["--features=big"]'
  end

  private def rebuilt_fixture
    dlext = RbConfig::CONFIG["DLEXT"]
    write("fixture/lib/fixture/native.#{dlext}", "the repository's build\n")
    write("fixture/fixture.gemspec", gemspec("fixture").sub(%(spec.license = "MIT"), %(spec.license = "MIT"\n  spec.extensions = ["ext/fixture/extconf.rb"])))
    write("fixture/ext/fixture/extconf.rb", <<~RUBY)
      File.write("built.txt", "rebuilt with \#{ARGV.inspect}\\n")
      File.write("Makefile", "all:\\n\\tcp built.txt native.#{dlext}\\n")
    RUBY
    git("add", ".")
    %(puts File.read(File.join(ARGV[0], "lib/fixture/native.#{dlext}")))
  end

  def test_a_missing_compiled_extension_fails
    error = assert_raises(PackageCheck::Failure) { check(target(extension: "lib/fixture/native")) }

    assert_includes error.message, "compile first"
  end

  private def write_crate(manifest_extra, dependencies: "")
    skip "cargo is not installed" unless system("cargo", "--version", out: File::NULL, err: File::NULL)

    write("fixture/Cargo.toml", %([workspace]\nmembers = ["ext/fixture"]\nresolver = "2"\n))
    manifest = "[package]\nname = \"fixture\"\nversion = \"0.1.0\"\nedition = \"2021\"\n#{dependencies}"
    write("fixture/ext/fixture/Cargo.toml", manifest)
    write("fixture/ext/fixture/src/lib.rs", "")
    system("cargo", "generate-lockfile", "--offline", chdir: File.join(@root, "fixture"), out: File::NULL,
      err: File::NULL, exception: true)
    # The lockfile comes from the valid manifest; the extra table lands after.
    write("fixture/ext/fixture/Cargo.toml", manifest + manifest_extra)
    git("add", ".")
  end

  def test_a_crate_that_resolves_alone_passes
    write_crate("")

    check(target(packaged: %w[lib ext Cargo.toml Cargo.lock], crate: "ext/fixture"))

    assert_includes @out.string, "ext/fixture resolves alone against the packaged Cargo.lock"
  end

  def test_a_crate_inheriting_from_a_missing_workspace_table_fails
    write_crate("\n[lints]\nworkspace = true\n")

    error = assert_raises(PackageCheck::Failure) do
      check(target(packaged: %w[lib ext Cargo.toml Cargo.lock], crate: "ext/fixture"))
    end

    assert_includes error.message, "cargo metadata"
  end

  # The two halves of rb_sys ship fixes separately, so the locked crate has
  # to satisfy the gem requirement the gemspec states.
  def test_a_locked_rb_sys_crate_outside_the_gem_requirement_fails
    write("fixture/ext/rb-sys/Cargo.toml", %([package]\nname = "rb-sys"\nversion = "0.9.1"\nedition = "2021"\n))
    write("fixture/ext/rb-sys/src/lib.rs", "")
    write_crate("", dependencies: %(\n[dependencies]\nrb-sys = { path = "../rb-sys" }\n))
    write("fixture/fixture.gemspec", gemspec("fixture", dependencies: [["rb_sys", "~> 0.9.900"]]))
    git("add", ".")

    error = assert_raises(PackageCheck::Failure) do
      check(target(packaged: %w[lib ext Cargo.toml Cargo.lock], crate: "ext/fixture"))
    end

    assert_match(/Cargo.lock pins rb-sys 0\.9\.\d+, but the gem requires rb_sys ~> 0\.9\.900/, error.message)
  end

  # REUSE-IgnoreStart
  FIXTURE_HEADER = "# SPDX-FileCopyrightText: 2026 Fixture\n# SPDX-License-Identifier: MIT\n"
  # REUSE-IgnoreEnd

  private def license_fixture
    skip "the REUSE tool is not installed" unless system("reuse", "--version", out: File::NULL, err: File::NULL)

    write("fixture/LICENSES/MIT.txt", File.read(File.expand_path("../../LICENSES/MIT.txt", __dir__)))
    %w[lib/fixture.rb lib/fixture/part.rb].each do |path|
      write("fixture/#{path}", "#{FIXTURE_HEADER}#{File.read(File.join(@root, 'fixture', path))}")
    end
    git("add", ".")
  end

  def test_a_package_with_its_licensing_passes_reuse
    license_fixture

    check(target(packaged: %w[lib LICENSES], reuse: true))

    assert_includes @out.string, "✅ fixture: the package is REUSE-compliant on its own"
  end

  def test_a_package_relying_on_licensing_outside_it_fails_reuse
    license_fixture
    write("fixture/lib/fixture/bare.rb", "BARE = 1\n")
    git("add", ".")

    error = assert_raises(PackageCheck::Failure) { check(target(packaged: %w[lib LICENSES], reuse: true)) }

    assert_includes error.message, "reuse"
  end

  # A lint can fail and then pass on the next run (#583), so the failure
  # gives what the failed run printed. The stand-in for REUSE fails once.
  def test_a_failing_lint_is_reported_from_the_run_that_failed
    write("lint.rb", <<~RUBY)
      ran = File.join(__dir__, "ran")
      exit if File.exist?(ran)

      File.write(ran, "")
      warn "Could not read lib/fixture.rb"
      puts '{"non_compliant": {"read_errors": ["lib/fixture.rb"], "unused_licenses": []}}'
      exit 1
    RUBY

    error = assert_raises(PackageCheck::Failure) do
      PackageCheck.verify_licensing("fixture", @root, reuse: [Gem.ruby, File.join(@root, "lint.rb")])
    end

    assert_includes error.message, "fixture: reuse lint failed in the package (pid "
    assert_includes error.message, " exit 1):\nCould not read lib/fixture.rb\n  read_errors: lib/fixture.rb"
  end

  def test_a_lint_that_prints_no_report_is_reported_as_it_printed
    write("lint.rb", %(puts "no report"\nwarn "Traceback"\nexit 1\n))

    error = assert_raises(PackageCheck::Failure) do
      PackageCheck.verify_licensing("fixture", @root, unused_texts: true, reuse: [Gem.ruby, File.join(@root, "lint.rb")])
    end

    assert_includes error.message, "Traceback\nno report"
  end

  # Checks fixture's licensing as the packaging check does on Windows or
  # off it, with a stand-in for REUSE that prints +report+ and exits 1.
  private def check_licensing(report, windows:)
    write("lint.rb", "puts #{report.dump}\nwarn 'Traceback'\nexit 1\n")
    packaging = PackageCheck.new(root: @root, gems: [], out: @out, windows:,
      reuse: [Gem.ruby, File.join(@root, "lint.rb")])

    packaging.__send__(:verify_licensing, target(reuse: true), @root)
  end

  # A lint's report that lists +findings+ by kind, and each of +files+
  # under the license it names.
  private def lint_report(findings, files = {})
    described = files.map { |path, license| { path:, spdx_expressions: [{ value: license }] } }
    JSON.generate(non_compliant: findings, files: described)
  end

  # The lint fails now and then on CI's Windows runners, so there a failure
  # that names no licensing fault is quarantined (#583).
  def test_on_windows_a_lint_that_fails_naming_no_fault_is_reported_and_passes
    check_licensing(lint_report({ missing_licenses: {}, read_errors: ["lib/fixture.rb"] }), windows: true)

    assert_includes @out.string, "::warning::quarantined (#583), so the check passes: fixture: reuse lint failed"
    assert_includes @out.string, "Traceback\n  read_errors: lib/fixture.rb"
    refute_includes @out.string, "✅"
  end

  def test_on_windows_a_lint_that_crashes_is_reported_and_passes
    check_licensing("no report", windows: true)

    assert_includes @out.string, "Traceback\nno report"
  end

  def test_on_windows_a_lint_that_names_a_fault_fails
    report = lint_report({ missing_copyright_info: ["lib/fixture.rb"], read_errors: [] })

    assert_raises(PackageCheck::Failure) { check_licensing(report, windows: true) }
  end

  def test_on_windows_a_copyleft_file_fails_beside_a_read_error
    report = lint_report({ read_errors: ["lib/fixture.rb"] }, { "lib/notes.rb" => "GPL-3.0-only" })

    error = assert_raises(PackageCheck::Failure) { check_licensing(report, windows: true) }

    assert_includes error.message, "lib/notes.rb"
  end

  def test_off_windows_a_lint_that_fails_naming_no_fault_fails
    assert_raises(PackageCheck::Failure) do
      check_licensing(lint_report({ read_errors: ["lib/fixture.rb"] }), windows: false)
    end
  end

  # REUSE needs a file named for the license, and what it says doesn't
  # matter to these tests.
  private def license_file(license)
    write("fixture/LICENSES/#{license}.txt", "#{license}\n")
  end

  # A permissively licensed gem has no use for a file it may only share
  # alike, and one in a package came from outside the gem.
  def test_a_package_holding_a_share_alike_file_fails
    license_fixture
    license_file("CC-BY-SA-4.0")
    write("fixture/lib/fixture/notes.rb", "# SPDX-FileCopyrightText: 2026 Fixture\n# SPDX-License-Identifier: CC-BY-SA-4.0\n")
    git("add", ".")

    error = assert_raises(PackageCheck::Failure) { check(target(packaged: %w[lib LICENSES], reuse: true)) }

    assert_includes error.message, "fixture ships files under a share-alike or copyleft license"
    assert_includes error.message, "  lib/fixture/notes.rb"
    refute_includes error.message, "lib/fixture.rb"
  end

  def test_a_package_holding_a_file_that_may_be_had_under_a_permissive_license_passes
    license_fixture
    license_file("CC-BY-SA-4.0")
    write("fixture/lib/fixture/either.rb", "# SPDX-FileCopyrightText: 2026 Fixture\n# SPDX-License-Identifier: MIT OR CC-BY-SA-4.0\n")
    git("add", ".")

    check(target(packaged: %w[lib LICENSES], reuse: true))

    assert_includes @out.string, "no copyleft file"
  end

  {
    "MIT" => false,
    "MIT-0" => false,
    "Apache-2.0" => false,
    "CC0-1.0" => false,
    "CC-BY-4.0" => false,
    "CC-BY-SA-4.0" => true,
    "GPL-3.0-or-later" => true,
    "GPL-2.0+" => true,
    "AGPL-3.0-only" => true,
    "LGPL-2.1-or-later" => true,
    "MPL-2.0" => true,
    "EUPL-1.2" => true,
    "MIT OR GPL-3.0-only" => false,
    "MIT AND CC-BY-SA-4.0" => true,
    "(MIT OR Apache-2.0) AND GPL-2.0-only" => true,
    "Apache-2.0 OR (MIT AND LGPL-2.1-or-later)" => false,
    "GPL-2.0-only WITH Classpath-exception-2.0" => true,
    "GPL-3.0-only OR MPL-2.0" => true,
    "MIT or GPL-3.0-only" => false,
  }.each do |expression, expected|
    define_method("test_copyleft_#{expected}_for_#{expression.gsub(/\W+/, '_')}") do
      assert_equal expected, PackageCheck.copyleft?(expression), expression
    end
  end

  def test_copyleft_files_lists_each_path_whose_expression_is_copyleft
    report = {
"files" => [
  { "path" => "a.rb", "spdx_expressions" => [{ "value" => "MIT" }] },
  { "path" => "b.md", "spdx_expressions" => [{ "value" => "CC-BY-SA-4.0" }] },
  { "path" => "c.rb", "spdx_expressions" => [{ "value" => "MIT OR GPL-3.0-only" }] },
    ],
}

    assert_equal ["b.md"], PackageCheck.copyleft_files(report)
  end

  def test_unexpected_files_keeps_whole_path_segments
    gem = target(packaged: %w[lib LICENSE])

    assert_equal ["library/x.rb", "LICENSES/MIT.txt"],
      PackageCheck.unexpected_files(gem, ["lib/a.rb", "LICENSE", "library/x.rb", "LICENSES/MIT.txt"])
  end

  # A gem's design document sits in its docs folder, which is for the
  # people who change the gem (docs/contributors/design/repository.md,
  # "Layout"), so no gem's package may hold it.
  def test_no_gem_packages_its_docs_folder
    FERRO_GEMS.each do |gem|
      assert_equal ["docs/contributors/design.md"],
        PackageCheck.unexpected_files(gem.package_target, ["docs/contributors/design.md"]), gem.name
    end
  end
end
