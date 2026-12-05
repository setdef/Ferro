# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

require "prism"
require "rbs"
require_relative "ferro_gems"

# Finds documentation written where a gem's RDoc does not read it as
# documentation (docs/contributors/design/gate.md, "Doc comments in sig/").
#
# A gem's doc comments go on the declarations in its sig/, which RDoc 8.1
# reads as Markdown. RDoc also reads lib/, so a comment directly above a
# definition there would be documentation in a second place, and an RDoc
# directive there documents what sig/ already declares. In sig/, RDoc
# ignores a +private+ or +public+ line, so a method declared after one
# would be published as public, and the extension's +Native+ module
# belongs in a file of its own that RDoc never reads.
module DocPlacement
  # A comment line that documents a method or an attribute by an RDoc
  # directive.
  DIRECTIVE = /\A#+\s*:(?:method|singleton-method|attr|attr_reader|attr_writer|attr_accessor|call-seq):/

  # The calls that RDoc documents with the comment above them.
  DOCUMENTED_CALLS = %i[attr attr_reader attr_writer attr_accessor alias_method].freeze

  # Each place in the Ruby +source+ of +path+ that holds documentation:
  # a comment on the line directly above a definition RDoc documents, and
  # a comment that holds an RDoc directive. Each is "path:line: what".
  def self.ruby(path, source = File.read(path))
    result = Prism.parse(source)
    own_line = result.comments.reject(&:trailing?)
    ends = own_line.to_h { |comment| [comment.location.end_line, comment] }
    above = documented(result.value).filter_map do |line, what|
      "#{path}:#{line - 1}: a comment directly above #{what}" if ends.key?(line - 1)
    end
    directives = own_line.filter_map do |comment|
      "#{path}:#{comment.location.start_line}: an RDoc directive" if DIRECTIVE.match?(comment.slice.strip)
    end
    (above + directives).uniq.sort_by { |entry| entry[/:(\d+):/, 1].to_i }
  end

  # Each place in the signatures +source+ of +path+ that RDoc would
  # publish wrongly: a +private+ or +public+ line, and, outside a native
  # file, a +Native+ module.
  def self.sig(path, source = File.read(path))
    _, _, decls = RBS::Parser.parse_signature(source)
    found = []
    walk = lambda do |decl|
      next unless decl.respond_to?(:members)

      if decl.is_a?(RBS::AST::Declarations::Module) && decl.name.name == :Native && !FerroGem.hidden_sig?(path)
        found << "#{path}:#{decl.location.start_line}: the Native module; " \
          "move it to native.rbs (or native_<platform>.rbs), which RDoc does not read"
      end
      decl.members.each do |member|
        case member
        when RBS::AST::Members::Private, RBS::AST::Members::Public
          found << "#{path}:#{member.location.start_line}: a #{member.class.name.split('::').last.downcase} line; " \
            "mark each member instead, as in `private def name: ...`"
        else walk.call(member)
        end
      end
    end
    decls.each { |decl| walk.call(decl) }
    found
  end

  # Every violation in the Ruby files under +lib+ and the signature files
  # under +sig+.
  def self.violations(lib:, sig:)
    Dir.glob("**/*.rb", base: lib).sort.flat_map { |file| ruby(File.join(lib, file)) } +
      Dir.glob("**/*.rbs", base: sig).sort.flat_map { |file| sig(File.join(sig, file)) }
  end

  # The line and a name of each definition under +node+ that RDoc
  # documents with the comment above it.
  def self.documented(node, found = [])
    what = case node
    when Prism::DefNode then "def #{node.name}"
    when Prism::ClassNode then "class #{node.constant_path.slice}"
    when Prism::ModuleNode then "module #{node.constant_path.slice}"
    when Prism::ConstantWriteNode then "the constant #{node.name}"
    when Prism::ConstantPathWriteNode then "the constant #{node.target.slice}"
    when Prism::AliasMethodNode then "alias #{node.new_name.slice}"
    when Prism::CallNode then node.name.to_s if node.receiver.nil? && DOCUMENTED_CALLS.include?(node.name)
    end
    found << [node.location.start_line, what] if what
    node.compact_child_nodes.each { |child| documented(child, found) }
    found
  end
  private_class_method :documented
end
