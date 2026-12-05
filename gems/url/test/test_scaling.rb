# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# A loop of calls that each add one piece to a URL costs, in url, what its
# pieces cost: form_urlencoded's Serializer::append_pair and url's
# PathSegmentsMut::push write onto the end of the URL's serialization. A
# call that also copied the whole Url would cost the URL's length, and the
# loop would cost the square of the URL's final length
# (docs/contributors/design/gems/url.md, "Url is an entity").
class TestScaling < Minitest::Test
  include UrlSuite

  SMALL = 10_000
  LARGE = 80_000

  # Eight times the calls cost about eight times as long in a loop whose
  # calls each cost the same, and about 64 times as long in one whose calls
  # each cost the URL's length. 24 sits near the geometric mean of the two
  # (22.6), three times the first and well under the second: a loop that
  # copied the whole Url took 57 times as long for 160000 calls as for
  # 20000.
  LIMIT = 24

  # How many times a test measures both loops before it fails.
  TRIES = 3

  # Seconds to run +count+ calls of the block, which gets the call's number,
  # on a value +fresh+ makes.
  private def seconds(count, fresh)
    value = fresh.call
    start = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    count.times { |i| yield value, i }
    Process.clock_gettime(Process::CLOCK_MONOTONIC) - start
  end

  # Asserts that LARGE calls take less than LIMIT times as long as SMALL.
  # The first loop is not measured, so the measured loops run with the
  # code loaded and the allocator warm. Each try takes the shortest time
  # yet for each size, since a pause the machine takes for other work only
  # ever lengthens a loop, and the test ends at the first try under LIMIT.
  private def assert_linear(what, fresh, &call)
    seconds(SMALL, fresh, &call)
    small = large = Float::INFINITY
    TRIES.times do
      small = [small, seconds(SMALL, fresh, &call)].min
      large = [large, seconds(LARGE, fresh, &call)].min
      break if large / small < LIMIT
    end

    assert_operator large / small, :<, LIMIT,
      "#{what}: #{LARGE} calls took #{large.round(3)} s and #{SMALL} took #{small.round(3)} s, " \
        "#{(large / small).round(1)} times as long for #{LARGE / SMALL} times the calls"
  end

  def test_append_pair_on_a_url_costs_the_same_for_every_pair
    fresh = -> { Url.parse("http://example.com/#top").query_pairs_mut }
    assert_linear("Serializer#append_pair on a Url's query", fresh) do |serializer, i|
      serializer.append_pair("key#{i}", "value#{i}")
    end
  end

  def test_push_on_path_segments_mut_costs_the_same_for_every_segment
    fresh = -> { Url.parse("http://example.com/?q#top").path_segments_mut }
    assert_linear("PathSegmentsMut#push", fresh) do |segments, i|
      segments.push("segment#{i}")
    end
  end
end
