# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

require "test_helper"
require "fileutils"
require "optparse"
require "rbs"
require "rbs/cli"
require "tmpdir"
require_relative "../../tasks/ferro_gems"
require_relative "../../tasks/option_set_check"

# Tests the signatures only some builds have (FerroGem#feature_sigs): which
# files each build leaves out, that RBS validation, Steep, and rbs:parity
# are given that choice, and that each side is checked.
class TestFeatureSigs < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)

  SETS = { "envy" => %w[--features=envy], "other" => %w[--features=other] }.freeze

  private def gem(**overrides)
    FerroGem.new(short_name: "usage_lib", name: "ferro-usage_lib", crate: "ext/ferro_usage_lib",
      extension: "lib/ferro/usage_lib/ferro_usage_lib", packaged: [], native_namespace: "Ferro::UsageLib",
      platform_sigs: {}, platform_probe: "", smoke: "", option_sets: SETS, **overrides)
  end

  private def env(value)
    { FerroGem::OPTIONS => value }
  end

  private def split_gem
    gem(feature_sigs: {
      "envy" => { with: "sig/with_envy.rbs", without: "sig/without_envy.rbs" },
      "other" => { with: %w[sig/with_other.rbs sig/shared.rbs] },
    })
  end

  # What RBS says is wrong with the signatures that +arguments+ (rbs's
  # library options, with paths relative to the repository) read for
  # +ferro_gem+, or nil. It builds the definition of each class and module
  # that a feature's files declare, which is where RBS finds a method
  # declared twice, and checks every type in them, as +rbs validate+ does,
  # in this process. +rbs validate+ also builds every class of Ruby's and
  # of the gem's other files, which no choice of build changes, and a child
  # process loads the bundle again: both cost the hook's load minutes
  # (docs/contributors/design/gate.md, "Tests under the hook's load"). The
  # gate's rbs:validate still validates every declaration.
  private def rbs_problem(arguments, ferro_gem)
    options = RBS::CLI::LibraryOptions.new
    absolute = arguments.each_with_index.map { |argument, index| (arguments[index - 1] == "-I") ? File.join(ROOT, argument) : argument }
    OptionParser.new { |parser| options.setup_library_options(parser) }.order!(absolute)
    env = RBS::Environment.from_loader(options.loader).resolve_type_names
    builder = RBS::DefinitionBuilder.new(env:)
    validator = RBS::Validator.new(env:)
    files = ferro_gem.feature_sigs.values.flat_map { |sides| Array(sides[:with]) + Array(sides[:without]) }
      .map { |path| File.join(ROOT, ferro_gem.dir, path) }
    env.class_decls.each do |name, entry|
      next unless entry.each_decl.any? { |decl| files.include?(decl.location.buffer.name.to_s) }

      [builder.build_instance(name), builder.build_singleton(name)].each do |definition|
        definition.each_type { |type| validator.validate_type(type, context: nil) }
      end
    end
    nil
  rescue RBS::BaseError => e
    e.message
  end

  private def absent(subject, value)
    subject.absent_sigs(value, [subject]).map { |path| path.delete_prefix("gems/usage_lib/") }.sort
  end

  def test_a_gem_has_no_feature_signatures_unless_it_says_so
    plain = gem

    assert_empty plain.feature_sigs
    assert_empty plain.absent_sigs({}, [plain])
  end

  def test_the_default_build_has_each_features_without_file_and_lacks_its_with_file
    assert_equal %w[sig/shared.rbs sig/with_envy.rbs sig/with_other.rbs], absent(split_gem, {})
  end

  def test_a_build_with_the_feature_has_its_with_file_and_lacks_its_without_file
    assert_equal %w[sig/shared.rbs sig/with_other.rbs sig/without_envy.rbs], absent(split_gem, env("usage_lib:envy"))
  end

  def test_a_file_two_features_share_stays_in_a_build_with_either
    sharing = gem(feature_sigs: { "envy" => { with: "sig/shared.rbs" }, "other" => { with: "sig/shared.rbs" } })

    assert_equal %w[sig/shared.rbs], absent(sharing, {})
    assert_empty absent(sharing, env("usage_lib:envy"))
    assert_empty absent(sharing, env("usage_lib:other"))
  end

  def test_a_without_file_two_sets_list_is_left_out_of_a_build_with_either
    narrowing = gem(feature_sigs: {
      "envy" => { without: %w[sig/a.rbs sig/b.rbs] },
      "other" => { without: "sig/b.rbs" },
    })

    assert_empty absent(narrowing, {})
    assert_equal %w[sig/a.rbs sig/b.rbs], absent(narrowing, env("usage_lib:envy"))
    assert_equal %w[sig/b.rbs], absent(narrowing, env("usage_lib:other"))
  end

  # Steep leaves out the code an absent signature file describes: its
  # counterpart under lib/, where the gem has one.
  def test_absent_code_is_each_absent_signatures_counterpart_under_lib
    subject = gem(feature_sigs: { "envy" => { with: %w[sig/ferro/usage_lib/docs.rbs sig/ferro/usage_lib/native.rbs] } })

    assert_equal ["gems/usage_lib/lib/ferro/usage_lib/docs.rb"], subject.absent_code({}, [subject])
    assert_empty subject.absent_code(env("usage_lib:envy"), [subject])
  end

  def test_the_paths_are_relative_to_the_repository
    assert_equal ["gems/usage_lib/sig/with_envy.rbs"],
      gem(feature_sigs: { "envy" => { with: "sig/with_envy.rbs" } }).absent_sigs({}, []).take(1)
  end

  # RBS cannot leave a file out of a directory, so validation names the
  # files of a gem that has some left out.
  def test_rbs_validate_names_the_files_of_a_gem_with_signatures_a_build_lacks
    Dir.mktmpdir("ferro-feature-sigs") do |root|
      Dir.chdir(root) do
        FileUtils.mkdir_p("gems/usage_lib/sig/nested")
        %w[kept.rbs nested/also.rbs with_envy.rbs without_envy.rbs].each { |name| File.write("gems/usage_lib/sig/#{name}", "") }
        subject = gem(feature_sigs: { "envy" => { with: "sig/with_envy.rbs", without: "sig/without_envy.rbs" } })
        other = gem(short_name: "idna", feature_sigs: {})

        assert_equal [
          "-I",
          "gems/usage_lib/sig/kept.rbs",
          "-I",
          "gems/usage_lib/sig/nested/also.rbs",
          "-I",
          "gems/usage_lib/sig/without_envy.rbs",
          "-I",
          "gems/idna/sig",
          "validate",
        ], FerroGem.rbs_validate_arguments([subject, other], {}, [subject, other])
        assert_includes FerroGem.rbs_validate_arguments([subject], env("usage_lib:envy"), [subject]),
          "gems/usage_lib/sig/with_envy.rbs"
        refute_includes FerroGem.rbs_validate_arguments([subject], env("usage_lib:envy"), [subject]),
          "gems/usage_lib/sig/without_envy.rbs"
      end
    end
  end

  # A set that adds a feature names the files only its build has; one that
  # leaves features out, such as usage-lib's renderers, may name only the
  # files its build lacks.
  def test_every_feature_names_an_option_set_and_files_that_exist_and_do_not_overlap
    with_features = FERRO_GEMS.reject { |ferro_gem| ferro_gem.feature_sigs.empty? }

    refute_empty with_features
    with_features.each do |ferro_gem|
      ferro_gem.feature_sigs.each do |set, sides|
        assert_includes ferro_gem.option_sets.keys, set, "#{ferro_gem.name} has signatures for a set it does not offer"
        assert_empty sides.keys - %i[with without], "#{ferro_gem.name}: #{set}"
        with, without = sides.values_at(:with, :without).map { |paths| Array(paths) }
        refute_empty with + without, "#{ferro_gem.name}: #{set} names no file its build has or lacks"
        assert_empty with & without, "#{ferro_gem.name}: #{set}"
        (with + without).each do |path|
          assert File.file?(File.join(ROOT, ferro_gem.dir, path)), "#{ferro_gem.name}: #{path} is not a file"
        end
      end
    end
  end

  # The point of a file per side: in every build, RBS reads one declaration
  # of each method, so validation passes where a default and a feature
  # build would otherwise declare +env+ twice. Each build is a test of its
  # own, so each has its own time limit and its own shard
  # (docs/contributors/design/gate.md, "Tests under the hook's load").
  FERRO_GEMS.reject { |ferro_gem| ferro_gem.feature_sigs.empty? }.each do |ferro_gem|
    [nil, *ferro_gem.feature_sigs.keys].each do |set|
      name = "#{ferro_gem.short_name}_#{set || 'by_default'}".tr("-", "_")
      define_method(:"test_rbs_validates_#{name}") do
        choice = set ? env("#{ferro_gem.short_name}:#{set}") : {}
        arguments = FerroGem.rbs_validate_arguments([ferro_gem], choice)

        assert_nil rbs_problem(arguments, ferro_gem), "#{ferro_gem.name} #{set || 'by default'}"
      end
    end
  end

  # Left in together, the two sides declare one method twice: the failure
  # this mechanism exists to prevent.
  def test_rbs_refuses_both_sides_of_a_method_in_one_build
    ferro_gem = FERRO_GEMS.find { |each| each.feature_sigs.any? }
    both = ferro_gem.feature_sigs.values.flat_map { |sides| Array(sides[:with]) + Array(sides[:without]) }
      .flat_map { |path| ["-I", File.join(ferro_gem.dir, path)] }
    arguments = ["-I", File.join(ferro_gem.dir, "sig"), *both, "validate"]

    assert_match(/duplicated definitions/, rbs_problem(arguments, ferro_gem))
  end

  def test_steep_and_parity_leave_out_what_the_build_lacks
    assert_includes File.read(File.join(ROOT, "Steepfile")), "ignore_signature(*ferro_gem.absent_sigs)"
    assert_includes File.read(File.join(ROOT, "tasks/rbs.rake")), "gem.absent_sigs"
  end

  # Each option set's check builds the set, so it checks that build's
  # signatures too, with the set's FERRO_OPTIONS (OptionSetCheck), as the
  # gate jobs of CI that take the sets run them.
  def test_an_option_set_s_check_checks_signatures_against_the_option_set
    ferro_gem = FERRO_GEMS.find { |each| each.feature_sigs.any? }
    set = ferro_gem.feature_sigs.keys.first
    check = OptionSetCheck.new(ferro_gem, set, root: ROOT)

    assert_equal "#{ferro_gem.short_name}:#{set}", check.env.fetch("FERRO_OPTIONS")
    %w[rbs:validate steep rbs:parity].each do |task|
      assert_includes check.tasks, "#{task}:#{ferro_gem.short_name}"
    end
  end
end
