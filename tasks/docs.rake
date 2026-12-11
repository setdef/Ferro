# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

require_relative "doc_placement"
require_relative "doc_entries"
require_relative "doc_pages"
require_relative "doc_visibility"

namespace :docs do
  FERRO_GEMS.each do |gem|
    desc "Fail on documentation in #{gem.name}'s lib/, or a signature RDoc would publish wrongly"
    task "placement:#{gem.short_name}" do
      found = DocPlacement.violations(lib: File.join(gem.dir, "lib"), sig: File.join(gem.dir, "sig"))
      abort <<~ERROR if found.any?
        ❌ Documentation out of place in #{gem.name} (docs/contributors/design/gate.md, "Doc comments in sig/"):
        #{found.map { |line| "  #{line}" }.join("\n")}

        Write each doc comment on the declaration in sig/, and keep lib/'s comments inside the code they explain.
      ERROR

      puts "✅ #{gem.name} keeps its documentation in sig/"
    end
  end

  desc "Fail on documentation out of place in any gem"
  task placement: FERRO_GEMS.map { |gem| "docs:placement:#{gem.short_name}" }

  FERRO_GEMS.each do |gem|
    desc "Fail when #{gem.name}'s RDoc lists a method or attribute that Ruby keeps private"
    task "visibility:#{gem.short_name}" => "compile:#{gem.short_name}" do
      lib = File.join(gem.dir, "lib")
      requires = Dir.glob("ferro/*.rb", base: lib).map { |path| path.delete_suffix(".rb") }
      found = DocVisibility.violations(gem.dir, requires:)
      abort <<~ERROR if found.any?
        ❌ #{gem.name}'s RDoc lists what a caller cannot call (docs/contributors/design/gate.md, "Doc comments in sig/"):
        #{found.map { |line| "  #{line}" }.join("\n")}

        Declare it where RDoc does not read it, or in a form RDoc hides.
      ERROR

      puts "✅ #{gem.name}'s RDoc lists only what Ruby makes public"
    end
  end

  desc "Fail when any gem's RDoc lists a method or attribute that Ruby keeps private"
  task visibility: FERRO_GEMS.map { |gem| "docs:visibility:#{gem.short_name}" }

  FERRO_GEMS.each do |gem|
    desc "Fail when RubyGems' RDoc for #{gem.name} has a page for a constant Ruby keeps private"
    task "pages:#{gem.short_name}" => "compile:#{gem.short_name}" do
      lib = File.join(gem.dir, "lib")
      requires = Dir.glob("ferro/*.rb", base: lib).map { |path| path.delete_suffix(".rb") }
      found = DocPages.violations(gem.dir, requires:)
      abort <<~ERROR if found.any?
        ❌ RubyGems' RDoc for #{gem.name} has a page for what a caller cannot name (docs/contributors/design/gate.md, "Doc comments in sig/"):
        #{found.map { |line| "  #{line}" }.join("\n")}

        Define each private constant in a file under lib/ferro/<gem>/internal/, which the gemspec excludes, or make it public.
      ERROR

      puts "✅ #{gem.name}'s RDoc, as RubyGems builds it, has pages only for public constants"
    end
  end

  desc "Fail when any gem's RDoc, as RubyGems builds it, has a page for a constant Ruby keeps private"
  task pages: FERRO_GEMS.map { |gem| "docs:pages:#{gem.short_name}" }

  FERRO_GEMS.each do |gem|
    desc "Fail when a public method of #{gem.name}'s public classes and modules has no entry in ri or the HTML reference"
    task "entries:#{gem.short_name}" => "compile:#{gem.short_name}" do
      lib = File.join(gem.dir, "lib")
      requires = Dir.glob("ferro/*.rb", base: lib).map { |path| path.delete_suffix(".rb") }
      found = DocEntries.violations(gem.dir, namespace: gem.native_namespace, requires:)
      abort <<~ERROR if found.any?
        ❌ #{gem.name} answers methods that ri and the HTML reference know nothing of (docs/contributors/design/gate.md, "Doc comments in sig/"):
        #{found.map { |line| "  #{line}" }.join("\n")}

        Declare each, with its doc comment, on the public signature of the class or module that answers it.
      ERROR

      puts "✅ Every public method of #{gem.name}'s public classes and modules has an entry in ri and the HTML reference"
    end
  end

  desc "Fail when a public method of any gem's public classes and modules has no entry in ri or the HTML reference"
  task entries: FERRO_GEMS.map { |gem| "docs:entries:#{gem.short_name}" }
end
