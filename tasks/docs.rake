# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

require_relative "doc_placement"

namespace :docs do
  FERRO_GEMS.each do |gem|
    desc "Fail on documentation in #{gem.name}'s lib/, or a signature RDoc would publish wrongly"
    task "placement:#{gem.short_name}" do
      next puts "docs:placement:#{gem.short_name}: #{gem.name}'s doc comments are still in lib/" unless gem.docs_in_sig?

      found = DocPlacement.violations(lib: File.join(gem.dir, "lib"), sig: File.join(gem.dir, "sig"))
      abort <<~ERROR if found.any?
        ❌ Documentation out of place in #{gem.name} (doc/contributors/design/gate.md, "Doc comments in sig/"):
        #{found.map { |line| "  #{line}" }.join("\n")}

        Write each doc comment on the declaration in sig/, and keep lib/'s comments inside the code they explain.
      ERROR

      puts "✅ #{gem.name} keeps its documentation in sig/"
    end
  end

  desc "Fail on documentation out of place in any gem"
  task placement: FERRO_GEMS.map { |gem| "docs:placement:#{gem.short_name}" }
end
