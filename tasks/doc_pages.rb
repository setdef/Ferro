# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

require "json"
require "open3"
require "rbconfig"
require "tmpdir"

# Finds each page a gem's RDoc publishes for a class or module that Ruby
# keeps private (docs/contributors/design/gate.md, "Doc comments in
# sig/").
#
# RubyGems builds an installed gem's RDoc with RDoc 8.1's documentation
# hook, which parses the gem's files and renders every class and module it
# read. It never completes the store, the step that drops a class or
# module marked +:nodoc:+, so +:nodoc:+ hides nothing from the pages
# +gem install+ writes, and a +private_constant+ module gets a page a
# caller cannot name. A gemspec's +rdoc_options+ can leave the file that
# defines it out. So the check runs that hook over the gem's own
# gemspec, renders the pages, loads the gem, and looks up each page's
# constant. A page for a constant Ruby does not define is left alone,
# since a gem documents one platform's API on every platform.
module DocPages
  # Each page RubyGems' RDoc builds for the gem in +dir+ whose constant
  # Ruby keeps private, as "Name (file): what", once the files in
  # +requires+ are loaded from the gem's lib/. A child process loads the
  # gem, so the caller's process never does. Raises RuntimeError when that
  # process fails.
  def self.violations(dir, requires:)
    script = "require #{__FILE__.dump}; DocPages.report(ARGV.fetch(0), ARGV.drop(1))"
    out, err, status = Open3.capture3(RbConfig.ruby, "-I", File.join(dir, "lib"), "-e", script, dir, *requires)
    raise "the RDoc pages check failed in #{dir}:\n#{err}" unless status.success?

    JSON.parse(out)
  end

  # Loads +requires+, builds the gem's pages, and prints each one for a
  # private constant, as JSON. Runs in the child process violations
  # starts. RubyGems' hook talks on standard output, so it writes to
  # standard error meanwhile.
  def self.report(dir, requires)
    requires.each { |path| require path }
    found = begin
      $stdout = $stderr
      published(dir)
    ensure
      $stdout = STDOUT
    end
    puts JSON.generate(found.filter_map { |mod| verdict(mod) })
  end

  # The classes and modules that have a page once the hook has built the
  # gem in +dir+ as it does at install: each a Hash of its name and the
  # files RDoc read it from.
  def self.published(dir)
    require "rdoc"
    require "rdoc/rubygems_hook"
    hook_class = Class.new(RDoc::RubyGemsHook) do
      # The classes and modules the hook's parse read.
      def modules
        @rdoc.store.all_classes_and_modules.reject(&:is_alias_for)
      end
    end
    raise "RDoc #{RDoc::VERSION} cannot read signatures; the check needs RDoc 8.1 or later" if Gem::Version.new(RDoc::VERSION) < Gem::Version.new("8.1")

    Dir.mktmpdir do |docs|
      spec = Gem::Specification.load(Dir.glob(File.join(dir, "*.gemspec")).first)
      spec.define_singleton_method(:full_gem_path) { dir }
      spec.define_singleton_method(:doc_dir) { |type = nil| type ? File.join(docs, type) : docs }
      hook = hook_class.new(spec, true, false)
      Gem::DefaultUserInteraction.use_ui(Gem::SilentUI.new) { hook.generate }
      hook.modules.select { |mod| File.exist?(File.join(docs, "rdoc", mod.path)) }
        .map { |mod| { name: mod.full_name, files: mod.in_files.map(&:relative_name) } }
    end
  end

  # A line naming +mod+ when Ruby keeps its constant private; +nil+ when
  # the constant is public or Ruby defines no such constant.
  def self.verdict(mod)
    *parents, name = mod[:name].split("::")
    owner = parents.inject(Object) { |scope, part| scope.const_get(part, false) }
    return unless owner.const_defined?(name, false)
    return if owner.constants(false).include?(name.to_sym)

    "#{mod[:name]} (#{mod[:files].join(', ')}): RubyGems' RDoc builds a page for it, and Ruby makes its constant private"
  rescue NameError
    nil
  end
  private_class_method :verdict
end
