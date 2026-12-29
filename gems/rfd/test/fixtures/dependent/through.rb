# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require_relative "ferro_rfd_dependent"

# Has each of ferro-rfd's methods that reaches rfd run the extension's
# function in its place while it is on, so that a test of a method's
# contract tests what another gem's users get
# (test/through_another_gem.rb).
module FerroRfdDependent
  class << self
    attr_accessor :on
  end

  # A module that gives a class the methods that +calls+ lists, each with the
  # call of this gem's that runs in its place while FerroRfdDependent is on.
  # The methods are written as text, since another Ractor may not run a method
  # made from a block, and the tests of Ractors run beside these.
  def self.routed(calls)
    Module.new do
      calls.each do |name, call|
        class_eval(<<~RUBY, __FILE__, __LINE__ + 1)
          def #{name}(*arguments)                                           # def show(*arguments)
            FerroRfdDependent.on ? FerroRfdDependent.#{call} : super        #   FerroRfdDependent.on ? FerroRfdDependent.message_dialog(self) : super
          end                                                               # end
        RUBY
      end
    end
  end

  # The debug text of a value whose class in Ferro::Rfd is +name+, and the
  # terminal methods it has on this system, each through +function+.
  def self.routes(name, function = nil)
    pickers = %i[pick_file pick_files pick_folder pick_folders save_file pick_file_or_folder pick_files_or_folders]
      .select { |picker| function && Ferro::Rfd.const_get(name).method_defined?(picker) }
    { debug: "debug(#{name.dump}, self)", **pickers.to_h { |picker| [picker, "#{function}(#{picker.name.dump}, self)"] } }
  end

  {
    "FileDialog" => routes("FileDialog", "file_dialog"),
    "AsyncFileDialog" => routes("AsyncFileDialog", "async_file_dialog"),
    "MessageDialog" => { **routes("MessageDialog"), show: "message_dialog(self)" },
    "AsyncMessageDialog" => { **routes("AsyncMessageDialog"), show: "async_message_dialog(self)" },
    "Future" => { value: "value(self)" },
    "FileHandle" => { **routes("FileHandle"), read: "read(self)", write: "write(self, *arguments)" },
    "MessageLevel" => routes("MessageLevel"),
    "MessageButtons" => routes("MessageButtons"),
    "MessageDialogResult" => routes("MessageDialogResult"),
  }.each { |name, calls| Ferro::Rfd.const_get(name).prepend(routed(calls)) }
end
