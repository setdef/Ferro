# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "open3"
require "tmpdir"
require_relative "../../tasks/ferro_gems"
require_relative "../../tasks/needed_releases"

# Tests that each gem's next release requires releases of the gems it needs
# that hold the code it was checked with, and says so when the release it
# requires moves (docs/contributors/design/repository.md, "A gem another
# gem requires at its exact version"). Each test makes a repository of stand-ins for
# ferro-std, ferro-rb_sys, and ferro-bytes, and releases them as Cutter
# does: a version commit, a tag, and a commit that records the release in
# the CHANGELOG.
class TestNeededReleases < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)

  def setup
    @root = Dir.mktmpdir("needed-releases")
    git("init", "--quiet")
    git("commit", "--quiet", "--allow-empty", "--message", "start")
  end

  def teardown
    FileUtils.remove_entry(@root)
  end

  # Before its first release, a needed gem's code is in no release a gem
  # could run on in its place.
  def test_a_needed_gem_with_no_release_may_change_with_nothing_new
    std = add_gem("std")
    add_gem("rb_sys", needs: [std])
    write("gems/std/lib/ferro/std.rb", "# changed\n")
    commit

    assert_empty problems
  end

  def test_a_change_to_a_released_needed_gems_code_with_nothing_new_is_a_problem
    std = add_gem("std", entry: "Loads std.")
    rb_sys = add_gem("rb_sys", needs: [std], entry: "Loads rb-sys.")
    release(std => "0.1.0", rb_sys => "0.1.0")
    write("gems/std/lib/ferro/std/internal/dll_folders.rb", "# a new arity\n")
    commit

    expected = "gems/std/lib/ferro/std/internal/dll_folders.rb differs from ferro-std/v0.1.0's, and " \
      "gems/std/CHANGELOG.md lists nothing new, so the next release of ferro-rb_sys would run on ferro-std 0.1.0 " \
      "without the change: add an entry to gems/std/CHANGELOG.md for it"

    assert_equal [expected], problems
  end

  def test_an_entry_releases_the_change
    std = add_gem("std", entry: "Loads std.")
    rb_sys = add_gem("rb_sys", needs: [std], entry: "Loads rb-sys.")
    release(std => "0.1.0", rb_sys => "0.1.0")
    write("gems/std/lib/ferro/std.rb", "# changed\n")
    unreleased(std, "### Changed\n\n- **Breaking:** `DllFolders.native_folder` takes the extension's path.\n")
    commit

    assert_empty problems
  end

  # The gemspec, the crates, and the patched crates a gem takes are its code
  # too.
  def test_a_change_to_the_gemspec_a_crate_or_a_patched_crate_is_a_change_to_the_code
    write("vendor/demo.patch", "one\n")
    std = add_gem("std", entry: "Loads std.")
    write("gems/std/Cargo.toml", %(demo = { path = "vendor/demo_std" }\n))
    rb_sys = add_gem("rb_sys", needs: [std], entry: "Loads rb-sys.")
    release(std => "0.1.0", rb_sys => "0.1.0")
    %w[vendor/demo.patch gems/std/ferro-std.gemspec gems/std/ext/ferro_std/extconf.rb gems/std/Cargo.lock].each { |path| write(path, "two\n") }
    commit

    assert_equal %w[gems/std/Cargo.lock gems/std/ext/ferro_std/extconf.rb gems/std/ferro-std.gemspec vendor/demo.patch],
      problems.map { |problem| problem[/\A(\S+) differs/, 1] }.sort
  end

  # A release of a needed gem need not wait for its documents.
  def test_a_change_to_a_document_needs_no_release
    std = add_gem("std", entry: "Loads std.")
    rb_sys = add_gem("rb_sys", needs: [std], entry: "Loads rb-sys.")
    release(std => "0.1.0", rb_sys => "0.1.0")
    %w[README.rdoc sig/ferro/std.rbs LICENSES/MIT.txt].each { |path| write("gems/std/#{path}", "changed\n") }
    commit

    assert_empty problems
  end

  # From the tag until Cutter records the release, Unreleased still lists the
  # released entries, and Cutter counts none of them as new.
  def test_the_entries_of_a_release_cutter_has_not_recorded_are_not_new
    std = add_gem("std", entry: "Loads std.")
    rb_sys = add_gem("rb_sys", needs: [std], entry: "Loads rb-sys.")
    tag_release(std => "0.1.0", rb_sys => "0.1.0")
    write("gems/std/lib/ferro/std.rb", "# changed\n")
    commit

    assert_equal 1, problems.size
    assert_match(%r{\Agems/std/lib/ferro/std.rb differs from ferro-std/v0.1.0's}, problems.first)
  end

  # ferro-bytes requires both ferro-std and ferro-rb_sys at their exact
  # versions, so a release of ferro-std that ferro-rb_sys doesn't follow
  # leaves ferro-bytes's next release requiring two versions of ferro-std.
  def test_a_needed_gem_whose_next_release_would_require_another_release_needs_an_entry
    std, rb_sys, = released_three
    unreleased(std, "### Fixed\n\n- A fix.\n")
    commit

    expected = "ferro-rb_sys's next release would require ferro-std 0.1.1, where ferro-rb_sys/v0.1.0 requires " \
      "0.1.0, and gems/rb_sys/CHANGELOG.md lists nothing new, so the next release of ferro-bytes would require " \
      "ferro-rb_sys 0.1.0, and with it ferro-std 0.1.0: add an entry to gems/rb_sys/CHANGELOG.md that says it " \
      "requires ferro-std 0.1.1"

    assert_equal [expected], problems

    unreleased(rb_sys, "### Changed\n\n- Requires ferro-std 0.1.1, which fixes a thing.\n")
    commit

    assert_empty problems
  end

  # An entry that says what the move is holds from before Cutter's version
  # commit until Cutter records the release.
  def test_an_entry_for_a_move_holds_through_the_release
    std, rb_sys, = released_three
    unreleased(std, "### Fixed\n\n- A fix.\n")
    unreleased(rb_sys, "### Changed\n\n- Requires ferro-std 0.1.1.\n")
    commit

    assert_empty problems
    write_versions(std => "0.1.1", rb_sys => "0.1.1")
    commit

    assert_empty problems
    tag(std => "0.1.1", rb_sys => "0.1.1")

    assert_empty problems
    record(std => "0.1.1", rb_sys => "0.1.1")
    commit

    assert_empty problems
  end

  def test_a_gem_cutter_would_release_needs_releases_of_the_gems_it_needs
    std = add_gem("std")
    add_gem("rb_sys", needs: [std], entry: "Loads rb-sys.")

    expected = "ferro-rb_sys's next release would require ferro-std 0.1.0, which has no release, and " \
      "gems/std/CHANGELOG.md lists nothing new, so Cutter would not release it: add an entry to gems/std/CHANGELOG.md"

    assert_equal [expected], problems

    unreleased(std, "### Added\n\n- Loads std.\n")
    commit

    assert_empty problems
  end

  # Cutter's version commit writes a needed gem's new version into the
  # needs.yml of each gem that needs it, and nothing into that gem's
  # CHANGELOG, so the gem's next release has to say so itself.
  def test_a_gem_cutter_would_release_says_which_release_its_requirement_moved_to
    std = add_gem("std", entry: "Loads std.")
    rb_sys = add_gem("rb_sys", needs: [std], entry: "Loads rb-sys.")
    release(std => "0.1.0", rb_sys => "0.1.0")
    unreleased(std, "### Fixed\n\n- A fix.\n")
    commit
    release(std => "0.1.1")
    unreleased(rb_sys, "### Fixed\n\n- Requires ferro-std 0.1.10, which no release is.\n")
    commit

    expected = "ferro-rb_sys's next release would require ferro-std 0.1.1, where ferro-rb_sys/v0.1.0 requires " \
      "0.1.0, and no new entry in gems/rb_sys/CHANGELOG.md says so: add one that does, such as " \
      "\"Requires ferro-std 0.1.1.\""

    assert_equal [expected], problems

    unreleased(rb_sys, "### Fixed\n\n- Requires ferro-std 0.1.1, which fixes a thing.\n")
    commit

    assert_empty problems
  end

  # The version Cutter picks from the new entries (Cutter's
  # docs/explanation/versions.md, "The rules").
  def test_the_version_after_a_release_is_the_one_cutter_picks
    {
      ["0.1.0", "Fixed", "A fix."] => "0.1.1",
      ["0.1.0", "Added", "A method."] => "0.1.1",
      ["0.1.0", "Changed", "**Breaking:** A method."] => "0.2.0",
      ["0.1.0", "Removed", "A method."] => "0.2.0",
      ["1.2.3", "Fixed", "A fix."] => "1.2.4",
      ["1.2.3", "Security", "A fix."] => "1.2.4",
      ["1.2.3", "Deprecated", "A method."] => "1.3.0",
      ["1.2.3", "Changed", "**Breaking:** A method."] => "2.0.0",
    }.each do |(latest, heading, text), version|
      entries = [Changelog::Entry.new(heading: "Fixed", text: "Another fix."), Changelog::Entry.new(heading:, text:)]

      assert_equal GemVersion.parse(version), NeededReleases.version_after(GemVersion.parse(latest), entries), [latest, heading, text].inspect
    end
  end

  # A needed gem's next version, as its new entries give it, is the one the
  # gems that need it would require.
  def test_a_needed_gems_new_entries_give_the_version_its_dependents_would_require
    std = add_gem("std", entry: "Loads std.")
    rb_sys = add_gem("rb_sys", needs: [std], entry: "Loads rb-sys.")
    release(std => "0.1.0", rb_sys => "0.1.0")
    unreleased(std, "### Removed\n\n- A method.\n")
    unreleased(rb_sys, "### Fixed\n\n- A fix.\n")
    commit

    assert_match(/would require ferro-std 0\.2\.0,/, problems.first)
  end

  # Raised by hand, as for 1.0.0, or by Cutter's version commit, version.rb
  # states the version the next release takes.
  def test_a_needed_gems_version_above_its_latest_release_is_its_next
    std = add_gem("std", entry: "Loads std.")
    rb_sys = add_gem("rb_sys", needs: [std], entry: "Loads rb-sys.")
    release(std => "0.1.0", rb_sys => "0.1.0")
    unreleased(std, "### Fixed\n\n- A fix.\n")
    unreleased(rb_sys, "### Fixed\n\n- A fix.\n")
    write_versions(std => "1.0.0")
    commit

    assert_match(/would require ferro-std 1\.0\.0,/, problems.first)
  end

  # The repository's gems, at the clone's tags, where the tests above use
  # stand-ins.
  def test_each_gems_next_release_requires_releases_that_hold_what_it_was_checked_with
    if ReleaseTags.of(ROOT).empty?
      flunk "this run has no tags to compare the gems with, and the pre-push hook and CI have them" if ReleaseTags.required?(ENV)
      skip "this clone has no tags to compare the gems with"
    end

    problems = NeededReleases.new(root: ROOT, gems: FERRO_GEMS).problems

    assert_empty problems, problems.join("\n")
  end

  private def problems
    NeededReleases.new(root: @root, gems: @gems.values).problems
  end

  # ferro-std, ferro-rb_sys, and ferro-bytes, each released as 0.1.0, as
  # ferro-rb_sys and ferro-bytes need them.
  private def released_three
    std = add_gem("std", entry: "Loads std.")
    rb_sys = add_gem("rb_sys", needs: [std], entry: "Loads rb-sys.")
    bytes = add_gem("bytes", needs: [std, rb_sys], entry: "Loads bytes.")
    release(std => "0.1.0", rb_sys => "0.1.0", bytes => "0.1.0")
    [std, rb_sys, bytes]
  end

  # Writes a stand-in for the gem +short_name+ that requires +needs+ at
  # their versions, with +entry+ under Unreleased, if any.
  private def add_gem(short_name, needs: [], entry: nil)
    @gems ||= {}
    gem = FerroGem.new(short_name:, name: "ferro-#{short_name}", crate: "ext/ferro_#{short_name}",
      extension: "lib/ferro/#{short_name}/ferro_#{short_name}", packaged: [], native_namespace: "Ferro::Demo",
      platform_sigs: {}, platform_probe: "", smoke: "", rbs_libraries: [], needs: needs.map(&:short_name))
    @gems[gem.name] = gem
    dir = gem.dir
    write("#{dir}/CHANGELOG.md", "# Changelog\n\n## [Unreleased]\n")
    unreleased(gem, "### Added\n\n- #{entry}\n") if entry
    write("#{dir}/#{gem.version_file}", %(VERSION = "0.1.0"\n))
    write("#{dir}/lib/ferro/#{short_name}.rb", "# loads the extension\n")
    write("#{dir}/ext/ferro_#{short_name}/extconf.rb", "# builds the extension\n")
    write("#{dir}/#{gem.name}.gemspec", "# the gemspec\n")
    write("#{dir}/Cargo.lock", "# the lockfile\n")
    write("#{dir}/README.rdoc", "= #{gem.name}\n")
    write("#{dir}/#{gem.crate}/needs.yml", needs.map { |needed| %(#{needed.name}: "0.1.0"\n) }.join) unless needs.empty?
    gem
  end

  # Releases each gem at its version, as Cutter does from a passing run on
  # trunk: it tags the gems (#tag_release), and records each release in the
  # gem's CHANGELOG.
  private def release(versions)
    tag_release(versions)
    record(versions)
    commit
  end

  # Writes each gem's version into the version files, as Cutter's version
  # commit does, and tags that commit.
  private def tag_release(versions)
    write_versions(versions)
    commit
    tag(versions)
  end

  # Writes each gem's version into its version.rb and into each needs.yml
  # that lists it, as Cutter's version commit does.
  private def write_versions(versions)
    versions.each do |gem, version|
      write("#{gem.dir}/#{gem.version_file}", %(VERSION = "#{version}"\n))
      @gems.each_value do |each|
        needs = File.join(@root, each.dir, each.crate, "needs.yml")
        File.write(needs, File.read(needs).sub(/^#{gem.name}: "[^"]+"$/, %(#{gem.name}: "#{version}"))) if File.file?(needs)
      end
    end
  end

  private def tag(versions)
    versions.each { |gem, version| git("tag", "--annotate", "#{gem.name}/v#{version}", "--message", "#{gem.name}/v#{version}") }
  end

  # Moves the entries under Unreleased under a dated heading for each
  # version, as Cutter's record commit does.
  private def record(versions)
    versions.each do |gem, version|
      path = File.join(@root, gem.dir, gem.changelog)
      File.write(path, File.read(path).sub("## [Unreleased]\n", "## [Unreleased]\n\n## [#{version}] - 2026-12-25\n"))
    end
  end

  # Writes +text+ as everything under Unreleased in the gem's CHANGELOG.
  private def unreleased(gem, text)
    path = File.join(@root, gem.dir, gem.changelog)
    old = File.read(path)
    rest = old.partition("## [Unreleased]\n").last[/^## \[.*/m]
    File.write(path, "#{old.partition('## [Unreleased]').first}## [Unreleased]\n\n#{text}\n#{rest}")
  end

  private def write(relative, text)
    path = File.join(@root, relative)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, text)
  end

  private def commit
    git("add", "--all")
    git("commit", "--quiet", "--allow-empty", "--message", "change")
  end

  private def git(*)
    output, status = Open3.capture2e("git", "-c", "user.name=t", "-c", "user.email=t@example.com", *, chdir: @root)
    assert status.success?, output
    output
  end
end
