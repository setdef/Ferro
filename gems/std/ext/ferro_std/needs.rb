# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "yaml"

# The Ferro gems whose copies of a crate a gem's extension uses, each at a
# release that meets the requirement in the gem's needs.yml, as the gem's
# extconf.rb finds them: beside the gem in a checkout of the repository, as
# Bundler makes of a git source, or else installed, as RubyGems installs a
# dependency before the gem that needs it
# (gems/std/docs/contributors/design.md, "Finding the gems a gem needs"). needs.yml lists each gem with a requirement as RubyGems
# reads one: a version, for that release alone, or a range, such as
# <tt>~> 0.1.3</tt>.
class FerroStdNeeds
  # Raised when a needed gem is neither beside the gem nor installed at a
  # release that meets the requirement in needs.yml; the message says what
  # to install.
  class Missing < StandardError; end

  # [gem] The name of the gem that needs the others, as +ferro-bytes+.
  # [ext] The folder of that gem's extconf.rb and needs.yml.
  # [installed] What finds an installed gem by name and version:
  #   Gem::Specification, or anything that answers +find_by_name+ as it
  #   does, with the newest release that the requirement accepts.
  def initialize(gem, ext, installed: Gem::Specification)
    @gem = gem
    @ext = ext
    @installed = installed
    @requirements = YAML.safe_load_file(File.join(ext, "needs.yml"))
  end

  # The folder of the gem named +name+: the one beside the gem, or else that
  # of the newest installed release that meets the requirement in needs.yml.
  # A checkout has every gem in a folder of the gem's short name, at the
  # checkout's version, so a folder there that contains the gem's gemspec is
  # the gem; an installed gem's folder has the version in its name instead.
  def dir(name)
    beside = File.expand_path("../../../#{name.delete_prefix('ferro-')}", @ext)
    return beside if File.file?(File.join(beside, "#{name}.gemspec"))

    requirement = @requirements.fetch(name)
    begin
      @installed.find_by_name(name, requirement).gem_dir
    rescue Gem::MissingSpecError
      raise Missing, "#{@gem} builds with #{name} #{requirement}, and RubyGems finds no #{name} #{requirement}. " \
        "Install it first: gem install #{name} -v #{argument(requirement)}"
    end
  end

  # +requirement+ as a shell takes it in one argument: a range has a space,
  # and a <tt>></tt> that redirects.
  private def argument(requirement)
    requirement.include?(" ") ? %("#{requirement}") : requirement
  end
end
