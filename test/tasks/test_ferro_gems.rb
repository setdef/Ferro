# frozen_string_literal: true

require "test_helper"
require_relative "../../tasks/changelog"
require "fileutils"
require "open3"
require "tmpdir"
require_relative "../../tasks/ferro_gems"
require_relative "../../tasks/package_check"
require_relative "../../tasks/gem_version"

# Tests what the root tasks read from a FerroGem: where its version lives,
# whatever its name, and which signature files belong to other platforms.
class TestFerroGems < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)

  private def gem(**overrides)
    FerroGem.new(short_name: "notify_rust", name: "ferro-notify_rust", crate: "ext/ferro_notify_rust",
      extension: "lib/ferro/notify_rust/ferro_notify_rust", packaged: [], native_namespace: "Ferro::NotifyRust",
      platform_sigs: {}, platform_probe: "", smoke: "", **overrides)
  end

  # The name of a record of checked gems holds a bit for each gem at its
  # number (tasks/checked_runs.rb), so a new gem takes a number no gem has had.
  def test_every_gem_has_a_record_number_of_its_own
    numbers = FERRO_GEMS.to_h { |ferro_gem| [ferro_gem.short_name, ferro_gem.record_number] }
    unnumbered = numbers.reject { |_, number| number.is_a?(Integer) && !number.negative? }
    shared = numbers.keys.group_by { |short_name| numbers[short_name] }.values.select { |names| names.size > 1 }

    assert_empty unnumbered.keys, "give each of these gems a record_number that no gem has had"
    assert_empty shared, "these gems share a record_number"
  end

  # Most gems' signatures name only their own types and core's; one that
  # names a standard library's, as ferro-url names IPAddr, lists it.
  def test_a_gem_needs_no_standard_library_signatures_unless_it_says_so
    assert_empty gem.rbs_libraries
    assert_equal %w[ipaddr socket], gem(rbs_libraries: %w[ipaddr socket]).rbs_libraries
    assert_equal %w[ipaddr socket], FERRO_GEMS.find { |ferro_gem| ferro_gem.short_name == "url" }.rbs_libraries
  end

  # A gem's sig/manifest.yaml is the one list of its libraries: rbs -I reads
  # no manifest, so the checks that pass -I take the list from it. A Ferro
  # gem listed there is no standard library, and needs names it.
  def test_a_gem_s_libraries_are_those_its_manifest_lists
    assert_equal %w[ipaddr socket], gem(short_name: "url").rbs_libraries
    assert_empty gem(short_name: "urlpattern").rbs_libraries
  end

  # rbs validate loads each standard library once, before the gems'
  # signature directories, so a gem's IPAddr resolves.
  def test_rbs_validate_loads_the_libraries_the_gems_name
    plain = gem
    urlish = gem(short_name: "url", rbs_libraries: %w[ipaddr socket])
    other = gem(short_name: "idna", rbs_libraries: %w[ipaddr])

    assert_equal [
      "-r",
      "ipaddr",
      "-r",
      "socket",
      "-I",
      "gems/notify_rust/sig",
      "-I",
      "gems/url/sig",
      "-I",
      "gems/idna/sig",
      "validate",
], FerroGem.rbs_validate_arguments([plain, urlish, other])
  end

  # A gem builds its test hooks only in the repository
  # (.agents/skills/bind-crate/SKILL.md, Test hooks): the compile passes
  # its extconf.rb the option, Cargo the feature, and the packaging check
  # rebuilds it from the package.
  def test_test_hooks_are_built_only_for_a_gem_that_has_them
    plain = gem
    hooked = gem(test_hooks: true)

    assert_empty plain.test_hooks_features
    assert_empty plain.test_hooks_config
    refute PackageCheck::Target.of(plain).rebuild
    assert_equal ["--features", "test-hooks"], hooked.test_hooks_features
    assert_equal ["--enable-test-hooks"], hooked.test_hooks_config
    assert PackageCheck::Target.of(hooked).rebuild
  end

  # Each gem that says it has test hooks declares the feature and reads
  # the option, so neither half can drift from the other.
  def test_every_gem_with_test_hooks_declares_the_feature_and_reads_the_option
    hooked = FERRO_GEMS.select(&:test_hooks)

    refute_empty hooked
    hooked.each do |ferro_gem|
      crate = File.join(ROOT, ferro_gem.dir, ferro_gem.crate)
      assert_match(/^\[features\]\n(?:#.*\n)*test-hooks = \[\]$/, File.read(File.join(crate, "Cargo.toml")), ferro_gem.name)
      assert_includes File.read(File.join(crate, "extconf.rb")), %(enable_config("test-hooks", false)), ferro_gem.name
    end
  end

  # A gem's extconf.rb has to find ferro-std before it can load ferro-std's
  # FerroStdNeeds, which finds the other gems, so each extconf.rb beside a
  # needs.yml contains a copy of the lines that do
  # (gems/std/docs/contributors/design.md, "Finding the gems a gem needs").
  def test_every_gems_extconf_finds_ferro_std_by_the_same_lines
    crates = FERRO_GEMS.to_h { |ferro_gem| [ferro_gem.name, File.join(ROOT, ferro_gem.dir, ferro_gem.crate)] }
    lines = crates.select { |_, crate| File.file?(File.join(crate, "needs.yml")) }
      .transform_values { |crate| File.read(File.join(crate, "extconf.rb"))[/^ferro_std = .*?(?=^require )/m] }

    assert lines.values.all?, "extconf.rb without the lines: #{lines.select { |_, found| found.nil? }.keys}"
    assert_equal 1, lines.values.uniq.size, "gems by their lines: #{lines.keys.group_by { |name| lines[name] }.values}"
  end

  # A gem that loads another gem, as ferro-urlpattern loads ferro-url,
  # names it, and the name must be one of the registered gems.
  def test_a_gem_needs_no_other_gem_unless_it_says_so
    assert_empty gem.needs
    assert_equal %w[url], gem(needs: %w[url]).needs
  end

  def test_every_needed_gem_is_registered_and_precedes_the_gem_that_needs_it
    names = FERRO_GEMS.map(&:short_name)
    FERRO_GEMS.each do |each|
      each.needs.each do |need|
        assert_includes names, need, "#{each.name} needs #{need}, which no registered gem is"
        assert_operator names.index(need), :<, names.index(each.short_name), "#{need} comes after #{each.name}"
      end
    end
  end

  # A gem whose Rust uses another gem's shared library compiles against the
  # crates that gem lists, copied into its own folder, and its package is
  # checked with them there.
  def test_a_gem_takes_the_library_crates_of_the_gems_it_needs
    rb_sys = gem(short_name: "rb_sys", name: "ferro-rb_sys",
      library_crates: { "ext/ferro_rb_sys_dylib" => "ext/ferro_rb_sys_dylib" })
    std = gem(short_name: "std", name: "ferro-std")
    user = gem(short_name: "user", needs: %w[std rb_sys])

    assert_empty std.needed_library_crates([std, rb_sys, user])
    assert_equal [[rb_sys, "ext/ferro_rb_sys_dylib", "ext/ferro_rb_sys_dylib"]],
      user.needed_library_crates([std, rb_sys, user])
    assert_empty PackageCheck::Target.of(gem).library_crates
  end

  def test_the_package_of_a_gem_that_uses_rb_sys_s_library_is_checked_with_its_crate
    bytes = FERRO_GEMS.find { |ferro_gem| ferro_gem.short_name == "bytes" }

    assert_includes PackageCheck::Target.of(bytes).library_crates,
      ["ferro-rb_sys", "ext/ferro_rb_sys_dylib", "ext/ferro_rb_sys_dylib"]
  end

  # A wrapped type added to a library later then moves no dependent's copy
  # (docs/contributors/design/repository.md, "A gem that depends on another
  # gem").
  def test_each_library_crate_goes_where_its_own_gem_holds_it
    held = FERRO_GEMS.flat_map { |ferro_gem| ferro_gem.library_crates.to_a }

    refute_empty held
    held.each { |source, folder| assert_equal source, folder }
  end

  # git ignores the copy of a library crate in each gem that needs the gem
  # holding it, which extconf.rb and the Rakefile write, whatever the gem,
  # and tracks the crate where its own gem holds it: the repository's
  # .gitignore ignores every copy, and the gem's .gitignore takes its own
  # crate back (docs/contributors/design/repository.md, "A gem that depends
  # on another gem").
  def test_git_ignores_every_copy_of_a_library_crate_and_tracks_each_where_its_gem_holds_it
    held = FERRO_GEMS.flat_map do |ferro_gem|
      ferro_gem.library_crates.keys.map { |source| File.join(ferro_gem.dir, source) }
    end.select { |folder| !git("ls-files", "--", folder).empty? }
    copies = FERRO_GEMS.flat_map do |ferro_gem|
      ferro_gem.needed_library_crates.map { |_, _, folder| File.join(ferro_gem.dir, folder) }
    end
    unregistered = "gems/a_gem/ext/ferro_a_later_gem_dylib"

    refute_empty held
    assert_empty ignored(held.map { |folder| "#{folder}/src/a_new_file.rs" })
    assert_equal [*copies, unregistered].map { |folder| "#{folder}/Cargo.toml" }.sort,
      ignored([*copies, unregistered].map { |folder| "#{folder}/Cargo.toml" }).sort
  end

  # The paths of +paths+ that git ignores by the repository's ignore files,
  # whether or not git tracks them.
  private def ignored(paths)
    output, = Open3.capture2("git", "check-ignore", "--no-index", "--stdin", "-z",
      stdin_data: paths.map { |path| "#{path}\0" }.join, chdir: ROOT)
    output.split("\0")
  end

  private def git(*arguments)
    output, status = Open3.capture2("git", *arguments, chdir: ROOT)
    raise "git #{arguments.join(' ')} failed" unless status.success?

    output
  end

  # A gem's signatures name the types of the gems it needs, as
  # ferro-urlpattern's name Ferro::Url::Url, so RBS reads theirs first.
  def test_a_gem_reads_the_signatures_of_the_gems_it_needs_first
    url = gem(short_name: "url", rbs_libraries: %w[ipaddr socket])
    pattern = gem(short_name: "urlpattern", needs: %w[url])
    router = gem(short_name: "router", needs: %w[urlpattern url])
    all = [url, pattern, router]

    assert_equal [url], url.with_needed(all)
    assert_equal [url, pattern], pattern.with_needed(all)
    assert_equal [url, pattern, router], router.with_needed(all)
    assert_equal %w[ipaddr socket], pattern.sig_libraries(all)
  end

  # Each gem needs every gem before it, as a gem lists each gem below it in
  # its needs, so a walk that followed every path from the last would take
  # twice as long for each gem added, and rake asks for every gem's as it
  # loads the tasks.
  def test_a_gem_with_many_needs_reads_the_needs_of_each_gem_once
    reads = Hash.new(0)
    names = Array.new(61) { |index| "g#{index}" }
    counted = Class.new(FerroGem) { define_method(:needs) { super().tap { reads[short_name] += 1 } } }
    all = names.each_with_index.map { |name, index| counted.new(**gem(short_name: name, needs: names.first(index)).to_h) }

    reads.clear

    assert_equal names, all.last.with_needed(all).map(&:short_name)
    assert_equal names.to_h { |name| [name, 1] }, reads
  end

  # CI's figures for how much a job holds count a gem that only holds a
  # crate for other gems' extensions apart from the others
  # (docs/contributors/design/gate.md, "Parts of the gate"). Once a gem
  # binds its crate's items, their Ruby takes more files.
  def test_a_gem_only_holds_a_library_when_it_has_one_and_no_ruby_but_its_loader_and_version
    kinds = FERRO_GEMS.to_h { |each| [each.short_name, each.library_only?] }

    assert_equal [true, true], kinds.values_at("memchr", "icu_properties")
    assert_equal [false, false, false], kinds.values_at("percent_encoding", "url", "tao")
    refute kinds.fetch("dirs"), "ferro-dirs has two Ruby files, and holds no library for other gems"
    refute gem(library_crates: { "ext/a" => "ext/a" }).library_only?
  end

  def test_a_need_that_no_gem_has_the_name_of_is_refused
    error = assert_raises(KeyError) { gem(needs: %w[nothing]).with_needed([]) }

    assert_includes error.message, "nothing"
  end

  def test_rbs_validate_reads_each_needed_gem_once_before_the_gems_that_need_it
    url = gem(short_name: "url", rbs_libraries: %w[ipaddr])
    pattern = gem(short_name: "urlpattern", needs: %w[url])
    all = [url, pattern]

    assert_equal %w[-r ipaddr -I gems/url/sig -I gems/urlpattern/sig validate],
      FerroGem.rbs_validate_arguments([pattern], {}, all)
    assert_equal %w[-r ipaddr -I gems/url/sig -I gems/urlpattern/sig validate],
      FerroGem.rbs_validate_arguments([url, pattern], {}, all)
  end

  def test_the_compile_task_of_a_gem_waits_for_the_gems_it_needs
    rake = File.read(File.join(ROOT, "tasks/compile.rake"))

    assert_includes rake, "*gem.needs.map"
  end

  # Steep checks each gem with the same signatures and libraries rbs
  # validate loads.
  def test_steep_targets_come_from_the_registered_gems
    steepfile = File.read(File.join(ROOT, "Steepfile"))

    assert_includes steepfile, "FERRO_GEMS.each"
    assert_includes steepfile, "ferro_gem.with_needed.each"
    assert_includes steepfile, "library(*ferro_gem.sig_libraries)"
  end

  # The version file sits beside the extension, whatever the gem's name.
  def test_the_version_file_sits_beside_the_extension
    assert_equal "lib/ferro/notify_rust/version.rb", gem(name: "ferro-other").version_file
  end

  def test_the_written_version_is_the_string_version_rb_holds
    Dir.mktmpdir do |root|
      FileUtils.mkdir_p(File.join(root, "gems/notify_rust/lib/ferro/notify_rust"))
      File.write(File.join(root, "gems/notify_rust/lib/ferro/notify_rust/version.rb"), %(VERSION = "1.0.0-beta.1"\n))

      assert_equal "1.0.0-beta.1", Dir.chdir(root) { gem.written_version }
    end
  end

  def test_every_registered_gem_has_a_written_version_that_parses
    Dir.chdir(ROOT) do
      FERRO_GEMS.each { |ferro_gem| refute_nil GemVersion.parse(ferro_gem.written_version) }
    end
  end

  def test_every_registered_gem_has_its_version_file
    FERRO_GEMS.each do |ferro_gem|
      path = File.join(ROOT, ferro_gem.dir, ferro_gem.version_file)

      assert_path_exists path
      assert_includes File.read(path), %(VERSION = "#{ferro_gem.spec.version}")
    end
  end

  # Cutter moves the Unreleased link at the bottom of the gem's
  # CHANGELOG.md when it records a release (tasks/changelog.rb), so a gem
  # without one cannot be released; ferro-global_hotkey's first release found
  # that out.
  def test_every_registered_gem_has_an_unreleased_link_to_move
    FERRO_GEMS.each do |ferro_gem|
      content = File.read(File.join(ROOT, ferro_gem.dir, ferro_gem.changelog))

      assert_match Changelog::UNRELEASED_LINK, content, "#{ferro_gem.name} has no [Unreleased]: link"
    end
  end

  def test_a_signature_file_two_platforms_share_is_foreign_only_to_the_third
    sigs = {
      "linux" => %w[sig/linux.rbs sig/deref.rbs],
      "macos" => "sig/apple.rbs",
      "windows" => %w[sig/windows.rbs sig/deref.rbs],
    }
    shared = gem(platform_sigs: sigs)

    assert_equal %w[sig/apple.rbs sig/windows.rbs].map { |path| "gems/notify_rust/#{path}" },
      shared.foreign_sigs("linux").sort
    assert_equal %w[sig/deref.rbs sig/linux.rbs sig/windows.rbs].map { |path| "gems/notify_rust/#{path}" },
      shared.foreign_sigs("macos").sort
  end

  # RDoc reads neither the Native module's signatures nor those of what
  # Ruby keeps internal (docs/contributors/design/gate.md, "Doc comments in
  # sig/").
  def test_a_hidden_signature_file_is_named_native_or_internal
    assert FerroGem.hidden_sig?("gems/arboard/sig/ferro/arboard/native.rbs")
    assert FerroGem.hidden_sig?("gems/arboard/sig/ferro/arboard/native_linux.rbs")
    assert FerroGem.hidden_sig?("gems/arboard/sig/ferro/arboard/internal.rbs")
    assert FerroGem.hidden_sig?("gems/arboard/sig/ferro/arboard/internal_windows.rbs")
    refute FerroGem.hidden_sig?("gems/arboard/sig/ferro/arboard/natives.rbs")
    refute FerroGem.hidden_sig?("gems/arboard/sig/ferro/arboard/international.rbs")
    refute FerroGem.hidden_sig?("gems/arboard/sig/ferro/arboard/linux.rbs")
  end

  # RDoc reads every gem's signatures but the hidden files, and its lib/
  # beside them; no list lets a gem keep its RDoc in lib/ alone.
  def test_rdoc_reads_every_gem_s_signatures_but_its_hidden_files
    Dir.mktmpdir do |root|
      sig = File.join(root, "gems/notify_rust/sig/ferro/notify_rust")
      FileUtils.mkdir_p(sig)
      %w[a.rbs native.rbs native_linux.rbs internal.rbs].each { |file| File.write(File.join(sig, file), "") }
      File.write(File.join(root, "gems/notify_rust/sig/ferro/notify_rust.rbs"), "")

      Dir.chdir(root) do
        assert_equal %w[gems/notify_rust/sig/ferro/notify_rust.rbs gems/notify_rust/sig/ferro/notify_rust/a.rbs],
          gem.documented_sigs
        assert_equal [
          "gems/notify_rust/README.rdoc",
          "gems/notify_rust/lib/**/*.rb",
          *gem.documented_sigs,
        ], gem.rdoc_files
      end
    end
  end

  def test_no_gem_can_opt_out_of_doc_comments_in_sig
    refute Object.const_defined?(:DOCS_IN_SIG), "DOCS_IN_SIG lets a gem keep its RDoc in lib/"
    refute_respond_to gem, :docs_in_sig?
    assert_raises(ArgumentError) { gem.documented_sigs(%w[url]) }
    assert_raises(ArgumentError) { gem.rdoc_files(%w[url]) }
  end
end
