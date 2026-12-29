# frozen_string_literal: true

require "test_helper"
require_relative "../../tasks/tao_keyboard"

# ferro-tao's committed keyboard constants, against the tao it locks.
class TestTaoKeyboard < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)

  def test_the_committed_files_are_what_the_generator_writes
    TaoKeyboard.files(ROOT).each do |path, text|
      assert_equal text, File.read(File.join(ROOT, path)), "#{path} is stale: run bundle exec rake codes:tao"
    end
  end
end
