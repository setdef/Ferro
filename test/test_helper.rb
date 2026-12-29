# frozen_string_literal: true

# The root tests read the repository's gems together; each gem's own tests
# live in gems/<name>/test.
require "minitest/autorun"
require "open3"
require "tmpdir"
require_relative "tracked"
