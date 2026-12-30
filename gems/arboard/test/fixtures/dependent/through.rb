# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require_relative "ferro_arboard_dependent"

# Has each of ferro-arboard's methods that reaches arboard run the
# extension's function in its place while it is on, so that a test of a
# method's contract tests what another gem's users get
# (test/through_another_gem.rb).
module FerroArboardDependent
  class << self
    attr_accessor :on
  end

  # A module that gives a class the methods that +calls+ lists, each with the
  # call of this gem's that runs in its place while FerroArboardDependent is
  # on. The methods are written as text, since another Ractor may not run a
  # method made from a block, and the tests of Ractors run through these.
  def self.routed(calls)
    Module.new do
      calls.each do |name, call|
        class_eval(<<~RUBY, __FILE__, __LINE__ + 1)
          def #{name}(*arguments)                                               # def text(*arguments)
            FerroArboardDependent.on ? FerroArboardDependent.#{call} : super    #   FerroArboardDependent.on ? FerroArboardDependent.get_text(self) : super
          end                                                                   # end
        RUBY
      end
    end
  end

  Ferro::Arboard::Clipboard.singleton_class.prepend(routed(new: "open(self)"))
  Ferro::Arboard::Get.prepend(routed(%i[text html image file_list].to_h { |name| [name, "get_#{name}(self)"] }))
  Ferro::Arboard::Set.prepend(routed(%i[text html image file_list].to_h { |name| [name, "set_#{name}(self, *arguments)"] }))
  Ferro::Arboard::Clear.prepend(routed(default: "clear(self)"))
  Ferro::Arboard::ImageData.prepend(routed(debug: 'debug("ImageData", self)'))
  %i[ContentNotAvailable ClipboardNotSupported ClipboardOccupied ConversionFailure Unknown].each do |variant|
    Ferro::Arboard::Error.const_get(variant).prepend(routed(debug: 'debug("Error", self)'))
  end
  if respond_to?(:clear_selection)
    Ferro::Arboard::Clear.prepend(routed(clipboard: "clear_selection(self, *arguments)"))
    Ferro::Arboard::LinuxClipboardKind.prepend(routed(debug: 'debug("LinuxClipboardKind", self)'))
  end
end
