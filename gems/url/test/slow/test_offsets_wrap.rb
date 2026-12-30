# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# The offsets are u32s on every system, and neither the gem nor url has code
# for macOS alone in what these tests call, so the file runs on Linux and
# Windows and not there.
return if RbConfig::CONFIG["host_os"].include?("darwin")

# A path change whose result passes 4 GiB while the path's own end stays
# under u32::MAX. url's restore_after_path (src/lib.rs:1803-1817) moves
# query_start and fragment_start with plain u32 arithmetic after its
# to_u32(..).unwrap() of the path's end, so a release build wraps them
# where it should panic. The gem puts the Url back and raises
# ParseError::Overflow (gems/url/docs/contributors/design.md, "Url is an
# entity").
#
# The Url holds 4 GiB that url writes, and the gem's copy of it another 4
# GiB, so a child holds about 8 GB however the test builds its Strings. The
# Strings it passes are zero bytes, which url percent-encodes to three
# bytes each and which Ruby allocates without writing, and the child reads
# the Url through Position slices, not copies of it, so the test's own
# Strings cost almost nothing beside those.
class TestOffsetsWrap < Minitest::Test
  include UrlSuite

  # What the child answers of a Url: the facts that read each offset, none
  # of them a copy of the path that outlives the question. The Url's path
  # ends under u32::MAX with 1029 bytes of query and fragment after it, so
  # a change to the path leaves it past u32::MAX, and a wrapped offset
  # moves the slice that starts at the query.
  FACTS = <<~'RUBY'
    max = (2**32) - 1
    url = Ferro::Url::Url.parse("http://h/?#{'q' * 1024}#frag")
    facts = lambda do
      tail = url[Ferro::Url::Position::BeforeQuery..]
      [url[...Ferro::Url::Position::BeforePath], tail.bytesize, tail.byteslice(0, 8), tail.byteslice(-8, 8),
       url.scheme, url.host_str, url.port, url.username, url.password, url.authority,
       url.origin.ascii_serialization, url.query.bytesize, url.query.getbyte(0), url.fragment]
    rescue StandardError => raised
      [raised.class.name, raised.message]
    end
    attempt = lambda do |&change|
      before = facts.call
      error = begin
        change.call
        nil
      rescue Exception => raised # rubocop:disable Lint/RescueException
        raised
      end
      { "error" => error&.class&.name, "before" => before, "after" => facts.call }
    end
  RUBY

  # 1 MiB segments of zero bytes, each 3 MiB encoded, up to a path 100
  # bytes or fewer under u32::MAX; the last push is the one that passes
  # the limit. The child holds the Url and the copy the gem takes of it.
  PUSH_PAST_THE_LIMIT = <<~'RUBY'
    segment = "\0" * (1 << 20)
    length = "http://h/".bytesize - 1
    segments = url.path_segments_mut
    while length + 1 + (3 * segment.bytesize) <= max - 100
      segments.push(segment)
      length += 1 + (3 * segment.bytesize)
    end
    last = "\0" * ((max - 100 - length - 1) / 3)
    attempt.call { segments.push(last) }
  RUBY

  # A path that ends 92 to 94 bytes under u32::MAX. The child holds the
  # String of 1.4 GB that is zero bytes, the copy the gem makes of it for
  # url, the Url, and the copy of that.
  SET_PATH_PAST_THE_LIMIT = <<~'RUBY'
    path = "/#{"\0" * ((max - 101) / 3)}"
    attempt.call { url.set_path(path) }
  RUBY

  {
    "a path segment that passes 4 GiB" => PUSH_PAST_THE_LIMIT,
    "a path that passes 4 GiB" => SET_PATH_PAST_THE_LIMIT,
  }.each do |change, script|
    define_method("test_#{change.tr(' ', '_')}_raises_overflow_and_keeps_the_url") do
      answer = TestWatchdog.exclusive_memory(CHILD_LIMIT) { |limit| in_child(FACTS + script, limit) }

      assert_equal "Ferro::Url::ParseError::Overflow", answer["error"]
      assert_equal answer["before"], answer["after"]
      assert_equal "frag", answer["after"].last
    end
  end
end
