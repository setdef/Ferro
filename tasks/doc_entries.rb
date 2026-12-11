# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

require "json"
require "open3"
require "rbconfig"
require_relative "gem_rdoc"

# Finds each public method of a gem's public classes and modules that has
# no entry in ri or the HTML reference (docs/contributors/design/gate.md,
# "Doc comments in sig/").
#
# ri and the HTML reference list a method under the class or module whose
# signature declares it, and ri looks a method up through the superclasses
# and included modules RDoc read from the signatures. A method a class
# takes from a module the gem keeps private has no entry either way: the
# module is declared in a file RDoc never reads. RDoc coverage counts only
# what RDoc read, so it passes. So the check loads the gem, asks Ruby for
# each public method of each public class and module that the gem itself
# defines, and looks for its entry in the RDoc store RubyGems builds the
# gem's pages from: on the class itself, or on the ancestor Ruby takes the
# method from, where RDoc knows that ancestor as one. A method Ruby defines
# (Object#dup, Comparable#between?) is in Ruby's reference.
module DocEntries
  # The class methods Data.define and Struct.new give a class, which
  # Ruby's reference documents on Data and Struct, as RbsParity has them.
  GENERATED = %i[[] members inspect keyword_init?].freeze

  # Each public method of the gem in +dir+ that has no entry, as
  # "Name#method (from Owner): what", once the files in +requires+ are
  # loaded from the gem's lib/ and +namespace+, the gem's module, names
  # every class and module of its own. A child process loads the gem, so
  # the caller's process never does. Raises RuntimeError when that process
  # fails.
  def self.violations(dir, namespace:, requires:)
    script = "require #{__FILE__.dump}; DocEntries.report(*ARGV.first(2), ARGV.drop(2))"
    out, err, status = Open3.capture3(RbConfig.ruby, "-I", File.join(dir, "lib"), "-e", script, dir, namespace, *requires)
    raise "the RDoc entries check failed in #{dir}:\n#{err}" unless status.success?

    JSON.parse(out)
  end

  # Loads +requires+, reads the gem in +dir+ as RDoc does, and prints each
  # public method of +namespace+'s classes and modules that RDoc has no
  # entry for, as JSON. Runs in the child process violations starts.
  def self.report(dir, namespace, requires)
    requires.each { |path| require path }
    puts JSON.generate(Reference.new(GemRDoc.store(dir), Object.const_get(namespace)).missing)
  end

  # A loaded gem's public classes and modules, beside the RDoc store read
  # from its files.
  class Reference
    def initialize(store, namespace)
      @store = store
      @namespace = namespace
    end

    # Each public method without an entry, sorted.
    def missing
      public_modules.flat_map { |mod| missing_in(mod) }.sort
    end

    # +@namespace+ and each class and module that a public constant of it,
    # or of one of them, names. A constant that names something under
    # another name, an alias, is left to that name.
    private def public_modules
      found = [@namespace]
      found.each do |owner|
        owner.constants(false).each do |constant|
          value = owner.const_get(constant, false)
          found << value if value.is_a?(Module) && value.name == "#{owner.name}::#{constant}"
        end
      end
      found
    end

    private def missing_in(mod)
      instance = mod.public_instance_methods.map { |name| [mod.instance_method(name), false] }
      singleton = mod.singleton_class.public_instance_methods.map { |name| [mod.method(name).unbind, true] }
      (instance + singleton).filter_map do |method, singleton_method|
        owner = owner_name(mod, method.owner) or next
        next if singleton_method && GENERATED.include?(method.name) && (mod < Data || mod < Struct)
        next if listed?(mod, owner, method.name.to_s, singleton_method)

        "#{mod.name}#{singleton_method ? '.' : '#'}#{method.name} (from #{owner}): " \
          "neither ri nor the HTML reference has an entry for it"
      end
    end

    # The name of the class or module where RDoc should list a method
    # +mod+ takes from +owner+: the class itself for a singleton class,
    # +mod+ for an anonymous one, such as the superclass
    # <tt>class Point < Data.define(:x)</tt> makes, and +nil+ for a method
    # Ruby or another gem defines.
    private def owner_name(mod, owner)
      named = owner.singleton_class? ? owner.attached_object : owner
      return mod.name if named.name.nil?

      named.name if named == @namespace || named.name.start_with?("#{@namespace.name}::")
    end

    # Whether ri finds an entry for +name+ looked up on +mod+: one RDoc
    # lists on +mod+, or on +owner+ where RDoc counts +owner+ among +mod+'s
    # ancestors, as ri walks them.
    private def listed?(mod, owner, name, singleton)
      [mod.name, *ancestors(mod.name)].any? do |candidate|
        [mod.name, owner].include?(candidate) && entry?(candidate, name, singleton)
      end
    end

    # The names of the superclasses and included modules RDoc read for the
    # class or module +name+, and theirs, as ri's Driver#ancestors_of walks
    # them.
    private def ancestors(name)
      found = []
      queue = [name]
      until queue.empty?
        rdoc = @store.find_class_or_module(queue.shift) or next
        rdoc.ancestors.map { |ancestor| ancestor.is_a?(String) ? ancestor : ancestor.full_name }.each do |ancestor|
          next if found.include?(ancestor)

          found << ancestor
          queue << ancestor
        end
      end
      found
    end

    # Whether RDoc lists +name+ as a method or an attribute's reader or
    # writer of the class or module named +candidate+.
    private def entry?(candidate, name, singleton)
      rdoc = @store.find_class_or_module(candidate) or return false
      rdoc.method_list.any? { |method| method.name == name && method.singleton == singleton } ||
        rdoc.attributes.any? do |attribute|
          attribute.singleton == singleton &&
            ((attribute.rw.include?("R") && attribute.name == name) ||
              (attribute.rw.include?("W") && "#{attribute.name}=" == name))
        end
    end
  end
end
