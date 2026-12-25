# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "yaml"

# The Ferro gems whose copies of a crate a gem's extension uses, each at the
# release the gem's needs.yml lists, as the gem's extconf.rb finds them:
# beside the gem in a checkout of the repository, as Bundler makes of a git
# source, or else installed, as RubyGems installs a dependency before the
# gem that needs it (gems/std/docs/contributors/design.md, "Finding the
# gems a gem needs").
class FerroStdNeeds
  # Raised when a needed gem is neither beside the gem nor installed at its
  # release; the message says what to install.
  class Missing < StandardError; end

  # [gem] The name of the gem that needs the others, as +ferro-bytes+.
  # [ext] The folder of that gem's extconf.rb and needs.yml.
  # [installed] What finds an installed gem by name and version:
  #   Gem::Specification, or anything that answers +find_by_name+ as it
  #   does.
  def initialize(gem, ext, installed: Gem::Specification)
    @gem = gem
    @ext = ext
    @installed = installed
    @versions = YAML.safe_load_file(File.join(ext, "needs.yml"))
  end

  # The version needs.yml lists for the gem named +name+.
  def version(name)
    @versions.fetch(name)
  end

  # The folder of the gem named +name+ at the version needs.yml lists. A
  # checkout has every gem in a folder of the gem's short name, at the
  # checkout's version, so a folder there that contains the gem's gemspec
  # is the gem; an installed gem's folder has the version in its name
  # instead.
  def dir(name)
    beside = File.expand_path("../../../#{name.delete_prefix('ferro-')}", @ext)
    return beside if File.file?(File.join(beside, "#{name}.gemspec"))

    @installed.find_by_name(name, "= #{version(name)}").gem_dir
  rescue Gem::MissingSpecError
    raise Missing, "#{@gem} builds with #{name} #{version(name)}, and RubyGems finds no #{name} #{version(name)}. " \
      "Install it first: gem install #{name} -v #{version(name)}"
  end
end
