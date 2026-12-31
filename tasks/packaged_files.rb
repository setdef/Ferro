# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

# The files a gemspec ships: those git tracks under the paths it names.
#
# Bundler evaluates every gemspec of the Gemfile as each Ruby under it starts,
# so a gemspec that asks git itself starts git once for every gem, in every
# such Ruby: 2.5 s of the 3 s one took to start on Windows with 77 gems. So
# git is asked once, for the whole repository.
module PackagedFiles
  ROOT = File.expand_path("..", __dir__)

  # The files git tracks in +dir+, a gem's folder, that are one of +paths+ or
  # lie under one, each relative to +dir+.
  def self.under(dir, paths)
    # gem build loads a gemspec by its name alone, from the gem's folder, so
    # +dir+, its __dir__, is then ".".
    folder = "#{File.realpath(dir).delete_prefix("#{ROOT}/")}/"
    tracked.filter_map do |file|
      next unless file.start_with?(folder)

      relative = file.delete_prefix(folder)
      relative if paths.any? { |path| relative == path || relative.start_with?("#{path}/") }
    end
  end

  def self.tracked
    @tracked ||= IO.popen(%w[git ls-files -z], chdir: ROOT, err: IO::NULL) { |ls| ls.readlines("\x0", chomp: true) }
  end
  private_class_method :tracked
end
