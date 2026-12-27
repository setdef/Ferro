# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"
require "fileutils"
require "tmpdir"
require File.join(File.dirname(TimeSuite.lib_of("ferro/rb_sys")), "ext", "ferro_rb_sys", "library_crate")
require File.join(File.dirname(TimeSuite.lib_of("ferro/std")), "ext", "ferro_std", "toolchain")

# Another Ferro gem's extension, built in a workspace of its own against
# time's shared library with the features ferro-time records, and kept in a
# folder without it, loads once ferro-time is loaded and fails without it:
# the system's loader gives it the copy ferro-time put in the process, and it
# calls time's code there. It takes a Date ferro-time made as time's Date,
# and ferro-time takes one it made, since the type record magnus checks each
# against is in the library. Where ferro-time was built with other features
# than the extension, requiring it raises before the extension loads
# (gems/time/docs/contributors/design.md, "A gem that uses ferro-time").
# test/fixtures/dependent stands for that gem.
class TestSharing < Minitest::Test
  include TimeSuite

  FIXTURE = File.join(ROOT, "test", "fixtures", "dependent")

  Features = Ferro::Time.const_get(:Features)

  # The library crates a gem that uses ferro-time writes into its folder, as
  # its extconf.rb writes them, each from the gem that carries it: the
  # crate's folder there, and the folder it goes to. Every gem ferro-time
  # requires carries one, but ferro-std; ferro-magnus carries the patched
  # magnus too, and ferro-time the patched time-macros.
  LIBRARY_CRATES = NEEDED_FEATURES.drop(1).zip(LIBS.drop(2)).to_h do |feature, lib|
    crate = "ferro_#{feature.delete_prefix('ferro/')}_dylib"
    [File.join(File.dirname(lib), "ext", crate), "ext/#{crate}"]
  end.merge(
    File.join(File.dirname(TimeSuite.lib_of("ferro/magnus")), "vendor", "magnus_magnus") => "vendor/magnus_magnus",
    File.join(ROOT, "ext", "ferro_time_core") => "ext/ferro_time_core",
    File.join(ROOT, "ext", "ferro_time_dylib") => "ext/ferro_time_dylib",
    File.join(ROOT, "vendor", "time_macros_time") => "vendor/time_macros_time"
  ).freeze

  # The folder of the fixture's gem, built once for the whole class, which is
  # removed when the tests end.
  def self.dependent
    @dependent ||= build_dependent(Dir.mktmpdir("ferro-time-dependent"))
  end

  # Copies the fixture into +dir+ with the library crates in it, and builds
  # it there as such a gem's extconf.rb builds its extension: with ferro-std's
  # toolchain, with std as a shared library in every crate, the dylibs among
  # them, and with the features the installed ferro-time records, which it
  # records in turn beside the extension. rb-sys's build script binds the
  # headers of this Ruby. Answers the folder that holds the extension, the
  # record, and the Ruby file that loads them.
  def self.build_dependent(dir)
    Minitest.after_run { FileUtils.rm_rf(dir) }
    workspace = File.join(dir, "dependent")
    FileUtils.cp_r(FIXTURE, workspace)
    LIBRARY_CRATES.each do |source, folder|
      FerroRbSysLibraryCrate.new(source:, folder:).write(workspace)
    end
    features = Features.installed(ROOT)
    toolchain = FerroStdToolchain.of
    env = UNBUNDLED.merge("RUSTFLAGS" => "-C prefer-dynamic", "RUBY" => RbConfig.ruby)
    output, status = Open3.capture2e(env, *cargo_command(toolchain, features, workspace, dir))
    raise "the fixture did not build:\n#{output}" unless status.success?

    install(toolchain, features, dir)
  end

  # Puts the extension the build left under +dir+ in a folder of its own,
  # with the record of +features+ and the Ruby file that loads them.
  def self.install(toolchain, features, dir)
    built = File.join(dir, "target", *toolchain.target, "release", "#{'lib' unless Gem.win_platform?}dependent.#{RbConfig::CONFIG['SOEXT']}")
    File.join(dir, "gem").tap do |folder|
      FileUtils.mkdir_p(folder)
      FileUtils.cp(built, File.join(folder, "dependent.#{RbConfig::CONFIG['DLEXT']}"))
      FileUtils.cp(File.join(FIXTURE, "ferro_time_dependent.rb"), folder)
      features.write(folder)
    end
  end

  # The Cargo command that builds the fixture's copy in +workspace+ into
  # +dir+ with +features+, linked as extconf.rb links the gem's extension,
  # for the target it builds for. The crates come from Cargo's cache, where
  # the gem's own compile put them.
  def self.cargo_command(toolchain, features, workspace, dir)
    target = toolchain.target ? ["--target", toolchain.target] : []
    paths = ["--manifest-path", File.join(workspace, "Cargo.toml"), "--target-dir", File.join(dir, "target")]
    options = features.cargo_features.flat_map { |feature| ["--features", feature] }
    ["cargo", "rustc", "--release", "--lib", "--offline", "--locked", *paths, *options, *target, "--", *toolchain.rustc_args]
  end

  # Built as the file loads, not inside a test: the build compiles rb-sys,
  # magnus, time, and the crates below them, which can take longer than the
  # test watchdog gives one test.
  dependent

  # Runs +script+ in a child Ruby that requires each of +features+ first,
  # and answers its standard output, standard error, and status.
  private def load_in_child(*features, script:)
    requires = features.map { |feature| "require #{feature.dump}" }.join("\n")
    Open3.capture3(UNBUNDLED.merge("PATH" => TimeSuite.path_without_native), RbConfig.ruby, *INCLUDES, "-",
      stdin_data: "#{requires}\n#{script}")
  end

  # The file a gem that uses ferro-time is required by, in +folder+.
  private def loader(folder = TestSharing.dependent)
    File.join(folder, "ferro_time_dependent.rb")
  end

  # Its build of time ends where ferro-time's does, at the year 999,999 where
  # ferro-time was installed with large-dates, and it calls time's code as it
  # loads.
  def test_the_extension_runs_on_the_time_ferro_time_was_built_with
    script = "print FerroTimeDependent::MAX_YEAR, ' ', FerroTimeDependent::NEW_YEAR_JULIAN_DAY"
    printed, errors, status = load_in_child(loader, script:)

    assert_predicate status, :success?, errors
    assert_equal "#{Ferro::Time::Date::MAX.year} #{Ferro::Time::Date.from_calendar_date(2027, Month::January, 1).to_julian_day}", printed
  end

  # The extension takes ferro-time's Date as time's, where magnus would raise
  # TypeError for one whose type record were the gem's extension's, and
  # ferro-time takes the one the extension makes.
  def test_a_date_crosses_between_ferro_time_and_the_extension
    script = <<~RUBY
      day = Ferro::Time::Date.from_calendar_date(2026, Ferro::Time::Month::December, 31)
      after = FerroTimeDependent.day_after(day)
      print after.class, " ", after, " ", after.next_day
    RUBY
    printed, errors, status = load_in_child(loader, script:)

    assert_predicate status, :success?, errors
    assert_equal "Ferro::Time::Date 2027-01-01 2027-01-02", printed
  end

  # ferro-libc and ferro-proc_macro2 put every library but time's in the
  # process.
  def test_the_extension_without_ferro_time_finds_no_time
    extension = File.join(TestSharing.dependent, "dependent")
    _, errors, status = load_in_child("ferro/libc", "ferro/proc_macro2", extension, script: "")

    refute_predicate status, :success?
    assert_match(/LoadError/, errors)
  end

  # The fixture's extension names the library it imports by its file name,
  # which is ferro-time's.
  def test_the_extension_imports_the_library_ferro_time_carries
    extension = File.join(TestSharing.dependent, "dependent.#{RbConfig::CONFIG['DLEXT']}")

    assert_includes File.binread(extension), TimeSuite.dylib
  end

  def test_ferro_time_records_the_features_it_was_built_with
    assert_equal Ferro::Time::FEATURES, Features.installed(ROOT).names
  end

  def test_a_ferro_time_with_no_record_is_to_be_installed_again
    Dir.mktmpdir("ferro-time-unrecorded") do |dir|
      error = assert_raises(Features::Missing) { Features.installed(dir) }

      assert_includes error.message, "install ferro-time again"
    end
  end

  # A gem built with ferro-time's other choice of large-dates, as after
  # ferro-time was installed again with that choice: requiring it names
  # ferro-time's choice and says to install the gem again, before the
  # extension, whose symbols the library may lack, loads.
  def test_requiring_a_gem_built_with_the_other_choice_says_to_install_it_again
    other = Ferro::Time::FEATURES.empty? ? ["large-dates"] : []
    choice = Ferro::Time::FEATURES.empty? ? "without features" : "with large-dates"
    Dir.mktmpdir("ferro-time-stale") do |folder|
      FileUtils.cp(loader, folder)
      Features.new(other).write(folder)
      _, errors, status = load_in_child(loader(folder), script: "")

      refute_predicate status, :success?
      assert_includes errors, "ferro-time is installed #{choice}, and ferro-time_dependent was built"
      assert_includes errors, "install ferro-time_dependent again (LoadError)"
    end
  end
end
