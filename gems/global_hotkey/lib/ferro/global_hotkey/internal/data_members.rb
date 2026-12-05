# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: Apache-2.0 OR MIT
#++

module Ferro
  module GlobalHotkey
    module DataMembers # :nodoc:
      NAMESPACE = "Ferro::GlobalHotkey::"

      def self.resolve(root = ::Data)
        root.subclasses.each do |klass|
          resolve(klass)
          next unless klass.name&.start_with?(NAMESPACE)

          # The two reads that make Ruby copy the members of Data.define's
          # class onto this subclass (struct.c, struct_ivar_get), which two
          # Ractors may not do at once. Data's own initialize, so that the
          # subclass's is not called.
          members = klass.__send__(:members).to_h { |name| [name, nil] }
          ::Data.instance_method(:initialize).bind_call(klass.allocate, **members)
        end
      end
    end
  end
end
