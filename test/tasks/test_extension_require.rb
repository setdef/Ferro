# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

require "test_helper"
require "fileutils"
require "tmpdir"
require_relative "../../tasks/ferro_gems"

# Tests that each gem loads its compiled extension the way RubyGems 4.1
# accepts (docs/contributors/design/gate.md, "The checks"). RubyGems builds an extension at install and copies
# it into the gem's lib only until RubyGems 4.2, so a require_relative of
# a path the gem does not package breaks there, and gem build on Ruby 4.1
# warns about it, which fails the packaging check. This applies the same
# rule on every Ruby, so the gate on 4.0 fails where a gem breaks it.
class TestExtensionRequire < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)

  #--
  # SPDX-SnippetBegin
  # SPDX-License-Identifier: MIT
  # SPDX-SnippetCopyrightText: 2006 Chad Fowler, Rich Kilmer, Jim Weirich and others
  # SPDX-SnippetComment: the rule of RubyGems 4.1.0.beta2's
  #   Gem::SpecificationPolicy#validate_extension_require_relative,
  #   lib/rubygems/specification_policy.rb:499-523
  #++

  # Each "file:line: require_relative PATH" in +files+, a gem's packaged
  # files relative to +dir+, that is a Ruby file under one of
  # +require_paths+ and names a path the gem does not package, with or
  # without ".rb".
  def self.unpackaged_require_relatives(dir, files, require_paths)
    files.select { |file| file.end_with?(".rb") && require_paths.any? { |path| file.start_with?("#{path}/") } }
      .flat_map do |file|
        File.foreach(File.join(dir, file)).with_index(1).filter_map do |line, lineno|
          required = line[/^\s*require_relative\s+["']([^"']+)["']/, 1] or next
          resolved = Pathname(File.dirname(file)).join(required).cleanpath.to_s
          next if files.any? { |packaged| packaged == "#{resolved}.rb" || packaged == resolved }

          "#{file}:#{lineno}: require_relative #{required.inspect}"
        end
      end
  end

  #--
  # SPDX-SnippetEnd
  #++

  FERRO_GEMS.each do |gem|
    define_method(:"test_#{gem.short_name.tr('-', '_')}_requires_its_extension_by_its_load_path") do
      dir = File.join(ROOT, gem.dir)
      spec = Dir.chdir(dir) { Gem::Specification.load(File.basename(gem.gemspec_path)) }
      assert_empty self.class.unpackaged_require_relatives(dir, spec.files, spec.require_paths)
    end
  end

  # The rule finds what RubyGems would warn about, and passes a
  # require_relative of a packaged file.
  def test_the_rule_finds_a_require_relative_of_an_unpackaged_file
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(File.join(dir, "lib/ferro/demo"))
      File.write(File.join(dir, "lib/ferro/demo.rb"), <<~RUBY)
        require_relative "demo/version"
        require_relative "demo/ferro_demo"
        require "ferro/demo/ferro_demo"
      RUBY
      File.write(File.join(dir, "lib/ferro/demo/version.rb"), "")
      files = %w[lib/ferro/demo.rb lib/ferro/demo/version.rb]

      assert_equal ['lib/ferro/demo.rb:2: require_relative "demo/ferro_demo"'],
        self.class.unpackaged_require_relatives(dir, files, ["lib"])
    end
  end

  # A path that climbs out of the file's folder names the same file once
  # it is resolved.
  def test_the_rule_passes_a_require_relative_that_climbs_to_a_packaged_file
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(File.join(dir, "lib/ferro/demo/sub"))
      FileUtils.mkdir_p(File.join(dir, "lib/ferro/demo/internal"))
      File.write(File.join(dir, "lib/ferro/demo/sub/part.rb"), <<~RUBY)
        require_relative "../internal/kept"
        require_relative "../internal/gone"
      RUBY
      File.write(File.join(dir, "lib/ferro/demo/internal/kept.rb"), "")
      files = %w[lib/ferro/demo/sub/part.rb lib/ferro/demo/internal/kept.rb]

      assert_equal ['lib/ferro/demo/sub/part.rb:2: require_relative "../internal/gone"'],
        self.class.unpackaged_require_relatives(dir, files, ["lib"])
    end
  end
end
