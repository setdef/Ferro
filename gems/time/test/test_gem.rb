# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# The gem names the time it binds in one place a user reads (README), one
# a tool reads (metadata), and two Cargo reads (manifest, lockfile). They
# must agree, and the features must be the ones
# gems/time/docs/contributors/design.md, "Builds and dependencies", lists.
class TestGem < Minitest::Test
  ROOT = TimeSuite::ROOT
  SPEC = Gem::Specification.load(File.join(ROOT, "ferro-time.gemspec"))

  private def locked(name)
    File.read(File.join(ROOT, "Cargo.lock"))[/^name = "#{name}"\nversion = "([^"]+)"$/, 1]
  end

  def test_the_metadata_names_the_locked_time
    assert_equal locked("time"), SPEC.metadata.fetch("time_version")
  end

  # The features docs/contributors/design/cargo-features.md builds in are on,
  # the ones it drops (serde, rand, quickcheck) are off, and large-dates is
  # the gem's own feature, forwarding to ferro_time_core's, to
  # ferro_time_dylib's, to time's, and to the vendored time-macros', which an
  # installer chooses (gems/time/docs/contributors/design.md, "Large dates").
  def test_the_manifest_pins_that_time_and_offers_large_dates
    manifest = File.read(File.join(ROOT, "ext/ferro_time/Cargo.toml"))
    time = manifest[/^time = .*$/]
    table = manifest[/^\[features\]\n(.*?)\n\n/m, 1].lines(chomp: true)

    assert_includes time, %(version = "=#{locked('time')}")
    assert_includes time,
      %(features = ["std", "formatting", "parsing", "local-offset", "macros"])
    refute_includes time, "large-dates"
    forwards = %w[ferro_time_core ferro_time_dylib time time_macros].map { |crate| %("#{crate}/large-dates") }
    assert_equal ["large-dates = [#{forwards.join(', ')}]"], table
    refute_includes File.read(File.join(ROOT, "Cargo.lock")), %(name = "rand")
  end

  # The build reports what the repository's compile chose: time's default
  # unless FERRO_OPTIONS names the gem's large-dates set
  # (tasks/ferro_gems.rb), so a build fails here when its options leak
  # into the default, or never reach Cargo.
  def test_the_build_reports_the_features_it_was_compiled_with
    set = ENV.fetch("FERRO_OPTIONS", "").split(",").map(&:strip).find { |each| each.start_with?("time:") }
    expected = { nil => [], "time:large-dates" => %w[large-dates] }.fetch(set)

    assert_equal expected, Ferro::Time::FEATURES
    assert_predicate Ferro::Time::FEATURES, :frozen?
    assert(Ferro::Time::FEATURES.all?(&:frozen?))
  end

  # Years run to 9999 in time's default build and to 999,999 with
  # large-dates (src/date.rs:33-43).
  def test_years_run_as_far_as_the_build_allows
    limit = TimeSuite::LARGE_DATES ? 999_999 : 9999
    assert_equal [-limit, limit], [Ferro::Time::Date::MIN.year, Ferro::Time::Date::MAX.year]
    assert_raises(Ferro::Time::Error::ComponentRange) do
      Ferro::Time::Date.from_calendar_date(limit + 1, Ferro::Time::Month::January, 1)
    end
  end

  def test_the_readme_names_that_time
    assert_includes File.read(File.join(ROOT, "README.rdoc")), "time #{locked('time')}"
  end

  def test_the_gem_takes_times_licenses_and_ruby_4
    assert_equal %w[Apache-2.0 MIT], SPEC.licenses.sort
    assert_equal Gem::Requirement.new(">= 4.0"), SPEC.required_ruby_version
    assert_equal "true", SPEC.metadata.fetch("rubygems_mfa_required")
  end
end
