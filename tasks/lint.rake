# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

require "rdoc/task"
require "rubocop/rake_task"

# rubocop, rubocop:autocorrect, and rubocop:autocorrect_all.
RuboCop::RakeTask.new

# RDoc reads each gem's lib/ and its sig/, but for the files that hold
# what Ruby keeps from users: the coverage check counts what a user's RDoc
# shows (docs/contributors/design/gate.md,
# "Doc comments in sig/").
RDoc::Task.new do |rdoc|
  rdoc.rdoc_dir = ENV["RDOC_OUTPUT"] || "tmp/rdoc"
  rdoc.main = "README.md"
  rdoc.rdoc_files.include("README.md", *FERRO_GEMS.flat_map(&:rdoc_files))
end

namespace :rdoc do
  # rdoc:coverage exits the process when anything is undocumented, so it
  # runs in a child process that can fail the gate without ending rake.
  desc "Fail unless every public class, module, method, and constant is documented"
  task :check do
    sh "bundle exec rake rdoc:coverage"
  end

  namespace :check do
    FERRO_GEMS.each do |gem|
      desc "Fail unless every public class, module, method, and constant of #{gem.name} is documented"
      task gem.short_name do
        sh "bundle", "exec", "rdoc", "-C", "-o", "tmp/rdoc-#{gem.short_name}", *Dir.glob(gem.rdoc_files)
      end
    end
  end
end

# RuboCop judges each file alone, so the pre-push gate inspects only the
# files a push changes (Impact; docs/contributors/design/gate.md, "What a push can affect"),
# and CI's run on trunk those changed since any gem's base.
namespace :rubocop do
  desc "Run RuboCop on the files changed since BASE, a commit or each gem's, that a whole run would inspect"
  task :changed, [:base] do |_, args|
    impact = Impact.for(args[:base], gems: FERRO_GEMS)
    arguments = impact.rubocop_arguments
    # A change to RuboCop's configuration, its version, or how it runs can
    # change any file's verdict.
    if impact.whole?("rubocop")
      sh "bundle", "exec", "rubocop"
    elsif arguments.empty?
      puts "rubocop:changed: no file changed that RuboCop inspects"
    else
      sh "bundle", "exec", "rubocop", *arguments
    end
  end
end

namespace :reuse do
  desc "Check licensing with the REUSE tool"
  task :lint do
    sh "reuse lint"
  end
end
