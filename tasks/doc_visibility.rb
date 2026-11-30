# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

require "json"
require "open3"
require "rbconfig"

# Finds each method and attribute a gem's RDoc lists that a caller outside
# its class cannot call (doc/contributors/design/gate.md, "Doc comments in
# sig/").
#
# RDoc 8.1 reads a gem's Ruby files and its signatures, and publishes
# some of what Ruby keeps private: a public +new+ for a class whose
# +initialize+ is declared, though Ruby makes +new+ private, and an
# attribute that Ruby makes private or protected. A reader who calls one
# gets NoMethodError. So the check runs RDoc over the files the gemspec
# gives it, as RubyGems does when it installs the gem, loads the gem, and
# compares what RDoc lists with what Ruby defines. A method Ruby does not
# define at all is left alone, since a gem documents one platform's API on
# every platform.
module DocVisibility
  # The gems, by short name, whose RDoc still lists something Ruby keeps
  # private, which the check passes over until each is fixed. A gem leaves
  # the list in the commit that fixes it.
  NOT_YET = %w[arboard rfd notify-rust global-hotkey idna url time usage-lib].freeze

  # Each listed method or attribute of the gem in +dir+ that Ruby keeps
  # from callers outside its class, as "Name (file): what", once the
  # files in +requires+ are loaded from the gem's lib/. A child process
  # loads the gem, so the caller's process never does. Raises RuntimeError
  # when that process fails.
  def self.violations(dir, requires:)
    script = "require #{__FILE__.dump}; DocVisibility.report(ARGV.fetch(0), ARGV.drop(1))"
    out, err, status = Open3.capture3(RbConfig.ruby, "-I", File.join(dir, "lib"), "-e", script, dir, *requires)
    raise "the RDoc visibility check failed in #{dir}:\n#{err}" unless status.success?

    JSON.parse(out)
  end

  # Loads +requires+, lists what RDoc publishes for the gem in +dir+, and
  # prints each item Ruby keeps from callers, as JSON. Runs in the child
  # process violations starts.
  def self.report(dir, requires)
    requires.each { |path| require path }
    puts JSON.generate(listed(dir).filter_map { |item| verdict(item) })
  end

  # Each method and attribute RDoc 8.1 lists for the gem in +dir+, from
  # the files its gemspec lists: its +require_paths+ and
  # +extra_rdoc_files+, with its +rdoc_options+. Each is a Hash of the
  # class or module's name, whether it is a method of the module itself (a
  # singleton), its name, the visibility RDoc gives it, and the file RDoc
  # read it from.
  def self.listed(dir)
    require "rdoc"
    raise "RDoc #{RDoc::VERSION} cannot read signatures; the check needs RDoc 8.1 or later" if Gem::Version.new(RDoc::VERSION) < Gem::Version.new("8.1")

    Dir.chdir(dir) do
      spec = Gem::Specification.load(Dir.glob("*.gemspec").first)
      options = RDoc::Options.new
      options.parse([*spec.rdoc_options, "--quiet", *spec.require_paths, *spec.extra_rdoc_files])
      options.finish
      store = RDoc::Store.new(options)
      rdoc = RDoc::RDoc.new
      rdoc.options = options
      rdoc.store = store
      # parse_files counts each file in the statistics RDoc#document sets
      # up, and RDoc offers no other way to give it them.
      rdoc.instance_variable_set(:@stats, RDoc::Stats.new(store, 0, options.verbosity))
      rdoc.parse_files(options.files)
      store.complete(options.visibility)
      store.all_classes_and_modules.sort_by(&:full_name).flat_map { |mod| members(mod) }
    end
  end

  # The methods and attribute accessors RDoc lists on +mod+.
  def self.members(mod)
    methods = mod.method_list.map { |method| entry(mod, method, method.name) }
    accessors = mod.attributes.flat_map do |attribute|
      names = []
      names << attribute.name if attribute.rw.include?("R")
      names << "#{attribute.name}=" if attribute.rw.include?("W")
      names.map { |name| entry(mod, attribute, name) }
    end
    methods + accessors
  end

  # The listing of +member+ of +mod+ under +name+.
  def self.entry(mod, member, name)
    {
      mod: mod.full_name,
      singleton: member.singleton,
      name:,
      visibility: member.visibility,
      file: member.file&.relative_name,
    }
  end
  private_class_method :entry
  private_class_method :members

  # A line naming +item+ when Ruby makes it private or protected and RDoc
  # lists it otherwise; +nil+ when Ruby agrees with RDoc, or defines no
  # such method.
  def self.verdict(item)
    mod = Object.const_get(item[:mod]) if Object.const_defined?(item[:mod])
    return unless mod.is_a?(Module)

    owner = item[:singleton] ? mod.singleton_class : mod
    actual = if owner.public_method_defined?(item[:name]) then :public
    elsif owner.protected_method_defined?(item[:name]) then :protected
    elsif owner.private_method_defined?(item[:name]) then :private
    end
    return if actual.nil? || actual == :public || actual == item[:visibility]

    "#{item[:mod]}#{item[:singleton] ? '.' : '#'}#{item[:name]} (#{item[:file]}): " \
      "RDoc lists it as #{item[:visibility]}, and Ruby makes it #{actual}"
  end
  private_class_method :verdict
end
