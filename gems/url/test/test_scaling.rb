# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# A loop of calls that each add one piece to a URL costs, in url, what its
# pieces cost: form_urlencoded's Serializer::append_pair and url's
# PathSegmentsMut::push write onto the end of the URL's serialization. A
# call that also copied the whole Url would cost the URL's length, and the
# loop would cost the square of the URL's final length
# (gems/url/docs/contributors/design.md, "Url is an entity").
class TestScaling < Minitest::Test
  include UrlSuite

  # Calls in each timed chunk, and chunks in a loop.
  CHUNK = 1_000
  CHUNKS = 80

  # Chunks at each end of the loop that the comparison keeps the fastest of.
  ENDS = 10

  # The loop's last chunks run on a URL about 15 times as long as its first
  # chunks' (7.5 and 0.5 times CHUNKS * CHUNK pieces long, on average), so a
  # call that copied the whole Url would cost them tens of times as much,
  # and a call that writes onto the end costs them about the same. 4 is
  # well above the second and well under the first.
  LIMIT = 4

  # How many times a test runs the loop before it fails.
  TRIES = 3

  # The seconds each chunk of CHUNK calls took, in a loop of CHUNKS chunks
  # of calls of the block, which gets the call's number, on a value +fresh+
  # makes.
  private def chunk_seconds(fresh)
    value = fresh.call
    Array.new(CHUNKS) do |chunk|
      start = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      CHUNK.times { |i| yield value, (chunk * CHUNK) + i }
      Process.clock_gettime(Process::CLOCK_MONOTONIC) - start
    end
  end

  # Asserts that the fastest of the loop's last chunks took less than LIMIT
  # times as long as the fastest of its first. A chunk takes about a
  # millisecond, so on a machine with more runnable processes than
  # processors some chunk at each end still runs without a pause, and a
  # pause only ever lengthens a chunk. The first loop is not measured, so
  # the measured loops run with the code loaded and the allocator warm.
  # The test ends at the first try under LIMIT. Two loops of different
  # lengths timed as wholes took 55 and 75 times as long for eight times
  # the calls on a loaded Mac, as pauses fell on the longer one
  # (setdef/Ferro#369).
  private def assert_linear(what, fresh, &call)
    chunk_seconds(fresh, &call)
    ratio = Float::INFINITY
    TRIES.times do
      chunks = chunk_seconds(fresh, &call)
      ratio = chunks.last(ENDS).min / chunks.first(ENDS).min
      break if ratio < LIMIT
    end

    assert_operator ratio, :<, LIMIT,
      "#{what}: the fastest of the last #{ENDS} chunks of #{CHUNK} calls took #{ratio.round(1)} times as long " \
        "as the fastest of the first #{ENDS}"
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
