# frozen_string_literal: true

require "test_helper"
require_relative "../../tasks/changelog"
require "fileutils"
require "tmpdir"
require_relative "../../tasks/ferro_gems"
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

  # Most gems' signatures name only their own types and core's; one that
  # names a standard library's, as ferro-url names IPAddr, lists it.
  def test_a_gem_needs_no_standard_library_signatures_unless_it_says_so
    assert_empty gem.rbs_libraries
    assert_equal %w[ipaddr socket], gem(rbs_libraries: %w[ipaddr socket]).rbs_libraries
    assert_equal %w[ipaddr socket], FERRO_GEMS.find { |ferro_gem| ferro_gem.short_name == "url" }.rbs_libraries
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
    refute plain.package_target.rebuild
    assert_equal ["--features", "test-hooks"], hooked.test_hooks_features
    assert_equal ["--enable-test-hooks"], hooked.test_hooks_config
    assert hooked.package_target.rebuild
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

  # A gem takes the shared folders of each gem it needs, directly or
  # through another (gems/runtime/docs/contributors/design.md, "A gem that
  # links the library").
  def test_a_gem_takes_the_shared_folders_of_the_libraries_it_links
    runtime = gem(short_name: "runtime", name: "ferro-runtime", shared: %w[ext/core vendor/magnus_runtime])
    url = gem(short_name: "url", name: "ferro-url", needs: %w[runtime], links: %w[runtime], shared: %w[ext/url_core])
    pattern = gem(short_name: "urlpattern", name: "ferro-urlpattern", needs: %w[url], links: %w[url])
    loader = gem(short_name: "loader", name: "ferro-loader", needs: %w[url])
    all = [runtime, url, pattern, loader]

    assert_empty runtime.takes(all)
    assert_empty loader.takes(all)
    assert_equal({ "ferro-runtime" => %w[ext/core vendor/magnus_runtime] }, url.takes(all))
    assert_equal({ "ferro-runtime" => %w[ext/core vendor/magnus_runtime], "ferro-url" => %w[ext/url_core] }, pattern.takes(all))
  end

  def test_a_gem_needs_each_gem_whose_library_it_links
    FERRO_GEMS.each { |each| assert_empty each.links - each.needs, each.name }
  end

  # Each gem's Cargo workspace takes each folder it takes from another gem
  # at that folder's path.
  def test_every_gems_cargo_toml_takes_its_shared_folders_where_they_are_copied
    FERRO_GEMS.each do |each|
      manifests = [File.join(each.dir, "Cargo.toml"), File.join(each.dir, each.crate, "Cargo.toml")]
        .map { |path| File.read(File.join(ROOT, path)) }.join
      each.takes.each_value.flat_map(&:itself).each do |folder|
        assert_match(%r{path = "(?:\.\./)*#{Regexp.escape(folder.delete_prefix('ext/'))}"|path = "#{Regexp.escape(folder)}"}, manifests,
          "#{each.name} takes #{folder}")
      end
    end
  end

  def test_the_runtime_shares_its_library_and_magnus
    assert_equal FerroRuntimeBuild::SHARED, FERRO_GEMS.find { |each| each.short_name == "runtime" }.shared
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
