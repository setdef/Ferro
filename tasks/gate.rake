# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

# The gate for one gem, while you work on it. The full gate (rake with no
# arguments) also covers the tooling, the other gems, licensing, RDoc, and
# the pins every gem must share.
namespace :gate do
  FERRO_GEMS.each do |gem|
    desc "Run every check for #{gem.name} alone, its desktop tests included"
    task gem.short_name => [
      "test:allow_desktop",
      "compile:#{gem.short_name}",
      "test:#{gem.short_name}",
      "rust:#{gem.short_name}",
      "steep:#{gem.short_name}",
      "rbs:parity:#{gem.short_name}",
      "package:check:#{gem.short_name}",
    ] do
      sh "bundle", "exec", "rubocop", gem.dir
    end
  end
end

# The pre-push hook's gate (doc/contributors/design/gate.md, "What a push can affect"): the checks a push can affect, chosen
# by Impact from the files it changes since BASE, the commit it replaces on
# the remote, or the whole gate when Impact cannot rule anything out.
namespace :gate do
  desc "Run the gate's checks for what changed since BASE, or every check"
  task :affected, [:base] => "test:allow_desktop" do |_, args|
    impact = Impact.between(args[:base], gems: FERRO_GEMS)
    puts "gate:affected: #{impact.description}"
    impact.tasks.each { |name| Rake::Task[name].invoke(args[:base]) }
  end
end

namespace :test do
  desc "Run the tests rake test runs, for what changed since BASE, or every one"
  task :affected, [:base] do |_, args|
    impact = Impact.between(args[:base], gems: FERRO_GEMS)
    puts "test:affected: #{impact.description}"
    impact.test_tasks.each { |name| Rake::Task[name].invoke }
  end
end
