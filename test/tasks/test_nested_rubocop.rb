# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

require "test_helper"
require "json"
require "rbconfig"

# gems/kdl/.rubocop.yml exists to list three more names for
# Lint/ConstantResolution than the root's .rubocop.yml does, since RuboCop
# reads one configuration for a file, the nearest. It inherits the root's
# and restates the two settings that name a path, which an inherited file
# reads from its own folder. A cop the root gains later with an Include or
# Exclude would be read from the wrong folder there, and a setting the
# nested file overrides would drift from the root's unseen. This test
# computes RuboCop's configuration for a file of ferro-kdl and for a file of
# another gem and refuses any difference but that one, naming the cop and
# the setting, or the files it selects differently.
class TestNestedRubocop < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)

  # The one difference the nested file is for: names added to a setting.
  ADDED = { "Lint/ConstantResolution" => { "Only" => %w[String Integer Float] } }.freeze

  # The settings that name paths, which are compared as the files they
  # select.
  PATHS = %w[Include Exclude].freeze

  # Run in a child Ruby, since loading RuboCop here would put its classes,
  # one of which redefines +name+, among the modules the other tests list.
  # It reads {"configs": [a file's path, ...], "files": [...]} from standard
  # input and answers in JSON, for each file's configuration as RuboCop
  # computes it: every section's settings but the ones that name paths, and
  # the files of +files+ each section looks at (the cop's own answer, or, for
  # AllCops, whether RuboCop inspects the file). A cop looks only at the
  # files RuboCop inspects, so each cop is asked about those alone, not about
  # the folder's Rust and Markdown files, which RuboCop never reads.
  CHILD = <<~RUBY
    require "json"
    require "rubocop"
    input = JSON.parse($stdin.read)
    answer = input.fetch("configs").map do |path|
      config = RuboCop::ConfigStore.new.for_file(path)
      inspected = input.fetch("files").select { |file| config.file_to_include?(file) && !config.file_to_exclude?(file) }
      sections = config.to_h.keys.select { |name| name == "AllCops" || name.include?("/") }
      sections.to_h do |name|
        cop = RuboCop::Cop::Registry.global.find_by_cop_name(name)&.new(config)
        files = cop ? inspected.select { |file| cop.relevant_file?(file) } : inspected
        [name, {"settings" => config.to_h.fetch(name).except("Include", "Exclude"), "files" => files}]
      end
    end
    puts JSON.generate(answer, allow_nan: true)
  RUBY

  # RuboCop's configurations for each of +paths+, as CHILD answers: a Hash
  # for each, from section name to its settings and the +files+ it selects.
  private def configs_for(paths, files)
    output, errors, status = Open3.capture3(RbConfig.ruby, "-e", CHILD, stdin_data: JSON.generate("configs" => paths, "files" => files),
      chdir: ROOT)
    raise "RuboCop failed: #{errors}" unless status.success?

    JSON.parse(output, allow_nan: true)
  end

  # What differs between +root+, the configuration for a file outside the
  # nested folder, and +nested+, the one inside, both as +configs_for+
  # gives them: as sentences, each setting that is not +root+'s plus
  # +added+, and each file that one configuration selects for a section and
  # the other does not.
  private def drift(root, nested, added: ADDED)
    (root.keys | nested.keys).sort.flat_map do |name|
      expected = root.dig(name, "settings").to_h.dup
      added.fetch(name, {}).each { |key, more| expected[key] = [*expected[key], *more] }
      actual = nested.dig(name, "settings").to_h
      differing = (expected.keys | actual.keys).sort.reject { |key| expected[key] == actual[key] }.map do |key|
        "#{name} #{key}: root gives #{expected[key].inspect}, nested gives #{actual[key].inspect}"
      end
      apart = root.dig(name, "files").to_a.union(nested.dig(name, "files").to_a) -
        root.dig(name, "files").to_a.intersection(nested.dig(name, "files").to_a)
      differing << "#{name} selects different files: #{apart.sort.first(5).map { |file| file.delete_prefix("#{ROOT}/") }.join(', ')}" unless apart.empty?
      differing
    end
  end

  private def section(settings, files = [])
    { "settings" => settings, "files" => files }
  end

  def test_the_check_finds_a_setting_that_differs
    root = { "Style/Foo" => section({ "Enabled" => true, "Max" => 3 }) }
    nested = { "Style/Foo" => section({ "Enabled" => true, "Max" => 4 }) }
    assert_equal ["Style/Foo Max: root gives 3, nested gives 4"], drift(root, nested, added: {})
  end

  def test_the_check_allows_only_the_added_names
    root = { "Style/Foo" => section({ "Only" => %w[A] }) }
    added = { "Style/Foo" => { "Only" => %w[B] } }
    assert_empty drift(root, { "Style/Foo" => section({ "Only" => %w[A B] }) }, added:)
    assert_equal ["Style/Foo Only: root gives [\"A\", \"B\"], nested gives [\"A\", \"C\"]"],
      drift(root, { "Style/Foo" => section({ "Only" => %w[A C] }) }, added:)
    assert_equal ["Style/Foo Only: root gives [\"A\", \"B\"], nested gives [\"A\"]"], drift(root, root, added:)
  end

  def test_the_check_finds_a_cop_the_nested_file_lacks
    root = { "Style/Foo" => section({ "Enabled" => true }) }
    assert_equal ["Style/Foo Enabled: root gives true, nested gives nil"], drift(root, {}, added: {})
  end

  def test_the_check_finds_files_a_cop_selects_differently
    root = { "Style/Foo" => section({}, %w[a.rb b.rb]) }
    nested = { "Style/Foo" => section({}, %w[b.rb c.rb]) }
    assert_equal ["Style/Foo selects different files: a.rb, c.rb"], drift(root, nested, added: {})
    assert_empty drift(root, root, added: {})
  end

  def test_the_nested_file_differs_from_the_root_only_by_the_names_it_adds
    kdl = Tracked.files(ROOT, "gems/kdl/**").map { |path| File.join(ROOT, path) }
    other = Tracked.files(ROOT, "gems/*/lib/**/*.rb").find { |path| !path.start_with?("gems/kdl/") }
    kdl_lib = kdl.find { |path| path.start_with?(File.join(ROOT, "gems/kdl/lib/")) }

    root, nested = configs_for([File.join(ROOT, other), kdl_lib], kdl)
    differences = drift(root, nested)

    assert_empty differences, "gems/kdl/.rubocop.yml has drifted from the root's .rubocop.yml; " \
      "restate the setting there, or the path it names, from the folder it is read in:\n#{differences.join("\n")}"
  end
end
