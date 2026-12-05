# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

require "test_helper"
require "open3"
require "rbconfig"
require "tasks/class_lookups"

# Tests ClassLookups (docs/contributors/design/translation.md, "Ractors"):
# which constant lookups it records, and that it fails the test that made one.
class TestClassLookups < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)

  def teardown
    ClassLookups.take
  end

  def test_a_class_looked_up_by_its_path_on_object_is_recorded_once_taken
    ClassLookups.record(Object, "Ferro::Gem::Native::Thing")

    assert_equal ["Ferro::Gem::Native::Thing"], ClassLookups.take
    assert_empty ClassLookups.take
  end

  def test_a_lookup_magnus_does_not_make_is_not_recorded
    ClassLookups.record(Object, :Native)
    ClassLookups.record(Object, "String")
    ClassLookups.record(String, "Ferro::Gem::Thing")

    assert_empty ClassLookups.take
  end

  def test_the_message_names_each_path_once_and_the_fix
    message = ClassLookups.message(%w[Ferro::A::B Ferro::A::B Ferro::A::C])

    assert_includes message, "Ferro::A::B, Ferro::A::C while the test ran"
    assert_includes message, "TypedData>::class(ruby)"
  end

  # A suite in a fresh Ruby, whose test makes +lookup+ the way magnus does:
  # a call of Object's const_get from C.
  private def run_suite(lookup)
    script = <<~RUBY
      $LOAD_PATH.unshift(#{ROOT.dump})
      require "tasks/class_lookups"
      require "minitest/autorun"
      module Ferro
        module Gem
          class Thing; end
        end
      end
      ClassLookups.watch
      ClassLookups.watch
      class TestFixture < Minitest::Test
        def test_first; #{lookup}; end
        def test_second; #{lookup}; end
      end
    RUBY
    Open3.capture2e(RbConfig.ruby, "-e", script, "--", "--seed", "1", chdir: ROOT)
  end

  def test_a_test_that_looks_a_class_up_fails_naming_it
    output, status = run_suite('Object.const_get("Ferro::Gem::Thing")')

    refute_predicate status, :success?, output
    assert_includes output, "2 runs, 2 assertions, 2 failures"
    assert_equal 2, output.scan("magnus looked up Ferro::Gem::Thing while the test ran").size, output
  end

  def test_a_test_that_looks_nothing_up_passes
    output, status = run_suite('Object.const_get(:String); Ferro::Gem.const_get("Thing")')

    assert_predicate status, :success?, output
    assert_includes output, "2 runs, 0 assertions, 0 failures"
  end

  # The child turns garbage collection off around its Ractor: on Windows with
  # Ruby 4.0, a collection that a Ractor starts there never finishes, the
  # child hangs, and which child does depends on its heap (measured: a child
  # that only had the repository on its load path hung, and one without did
  # not; with GC.disable, none did). The test checks only that a lookup in a
  # Ractor is not recorded, which no collection bears on.
  def test_a_lookup_in_another_ractor_is_not_recorded
    output, status = run_suite('GC.disable; Ractor.new { Object.const_get("Ferro::Gem::Thing") }.value')

    assert_predicate status, :success?, output
  end
end
