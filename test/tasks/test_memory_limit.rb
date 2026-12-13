# frozen_string_literal: true

require "test_helper"
require "tasks/memory_limit"

# Tests MemoryLimit, with this system's mechanism: a child that holds itself
# to what it uses plus some room gets NoMemoryError from Ruby for an
# allocation past the room, and still makes small ones.
class TestMemoryLimit < Minitest::Test
  SIZE = 64 << 20

  HELD = <<~RUBY
    require "tasks/memory_limit"
    size = Integer(ARGV.fetch(0))
    held = "\\0".b * size
    held.setbyte(size - 1, 1)
    MemoryLimit.hold(size / 2)
    begin
      copy = held + "x"
      puts "copied \#{copy.bytesize}"
    rescue NoMemoryError => e
      puts "NoMemoryError: \#{e.message}"
    end
    puts "small: \#{("a" * 4096).bytesize}"
  RUBY

  def test_an_allocation_past_the_room_raises_no_memory_error_and_small_ones_go_on
    output, status = MemoryLimit.run(HELD, SIZE)

    assert_predicate status, :success?, "the child ended with #{status.inspect}: #{output}"
    assert_equal "NoMemoryError: failed to allocate memory\nsmall: 4096\n", output
  end

  def test_the_same_allocation_without_the_limit_succeeds
    output, status = MemoryLimit.run(HELD.sub("MemoryLimit.hold(size / 2)", ""), SIZE)

    assert_predicate status, :success?, "the child ended with #{status.inspect}: #{output}"
    assert_equal "copied #{SIZE + 1}\nsmall: 4096\n", output
  end

  # A child under Bundler can take more than a second to start on Windows,
  # so the test asks only that the wait ends with no status.
  def test_a_child_past_its_time_is_killed
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    _, status = MemoryLimit.run("sleep", limit: 1)

    assert_nil status
    assert_operator Process.clock_gettime(Process::CLOCK_MONOTONIC) - started, :<, 20
  end

  # glibc gives a thread its own heap of address space, which a child can
  # have mapped as it measures its memory and gone once its limit is set
  # (MemoryLimit::CHILD_ENV), so no allocation the limit should refuse fits.
  def test_a_child_has_one_malloc_arena_on_every_system
    output, status = MemoryLimit.run('puts ENV.fetch("MALLOC_ARENA_MAX", "unset")')

    assert_predicate status, :success?, "the child ended with #{status.inspect}: #{output}"
    assert_equal "1\n", output
  end

  def test_every_system_ci_tests_has_a_mechanism
    refute_nil MemoryLimit::MECHANISM
  end
end
