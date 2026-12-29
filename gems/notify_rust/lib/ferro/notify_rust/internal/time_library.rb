# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

module Ferro
  module NotifyRust
    module TimeLibrary # :nodoc:
      def self.check!(folder, host_os: RbConfig::CONFIG["host_os"], installed: Ferro::Time::FEATURES)
        # Only macOS's extension uses time's library, so only there does
        # extconf.rb record the features it was built against.
        return unless folder && host_os.include?("darwin")

        Ferro::Std.const_get(:LibraryFeatures).read("ferro-time", folder).check!("ferro-notify_rust", installed)
      end
    end

    private_constant :TimeLibrary
  end
end
