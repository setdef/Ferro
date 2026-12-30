# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require_relative "ferro_notify_rust_dependent"

# Has each method through which ferro-notify_rust's Ruby reaches
# notify-rust run the extension's function in its place while it is on, so that
# a test of a public method's contract tests what another gem's users get
# (test/through_another_gem.rb). The extension answers the Ruby objects that
# ferro-notify_rust gives its users, and the methods here take each apart into
# the tag that the replaced method answers.
module FerroNotifyRustDependent
  class << self
    attr_accessor :on

    # The tag of +value+, or +nil+ for +nil+.
    def tag(value)
      value&.__send__(:to_native)
    end

    # The tag of a NotificationSettings.
    def settings_tag(settings)
      settings.deconstruct.map { |status| tag(status) }
    end
  end

  # Puts in front of each method of +owner+'s that +calls+ lists one that makes
  # this gem's call in its place while FerroNotifyRustDependent is on. The
  # methods are written as text, since another Ractor may not run a method made
  # from a block, and the tests of Ractors run through these. A build that lacks
  # a method has none to replace.
  def self.route(owner, calls)
    hidden, shown = %i[private_method_defined? public_method_defined?].map { |defined| calls.select { |name, _| owner.public_send(defined, name) } }
    owner.prepend(Module.new do
      hidden.merge(shown).each do |name, call|
        class_eval(<<~RUBY, __FILE__, __LINE__ + 1)
          def #{name}(*arguments)                                                    # def native_show(*arguments)
            return super unless FerroNotifyRustDependent.on                          #   return super unless FerroNotifyRustDependent.on
            FerroNotifyRustDependent.instance_exec(self, *arguments) { |#{call} }    #   FerroNotifyRustDependent.instance_exec(self, *arguments) { |holder| show(holder) }
          end                                                                        # end
        RUBY
      end
      private(*hidden.keys)
    end)
  end

  # What a Notification has, and a NotificationHandle that dereferences to one.
  BUILDER = {
    native_summary: "holder, text| set_summary(holder, text)",
    native_show: "holder| show(holder)",
    native_show_async: "holder| show_async(holder)",
    native_show_async_at_bus: "holder, bus| show_async_at_bus(holder, bus)",
    native_show_debug: "holder| show_debug(holder)",
    native_schedule: "holder, seconds| schedule(holder, seconds)",
    native_schedule_raw: "holder, timestamp| schedule_raw(holder, timestamp)",
  }.freeze

  HANDLE = {
    native_wait_for_action: "handle| wait_for_action(handle)",
    native_wait_for_response: "handle| tag(wait_for_response(handle))",
    native_on_close: "handle| tag(on_close(handle))",
    native_wait_for_action_async: "handle| tag(wait_for_action_async(handle))",
    native_release: "handle, by| release(handle, by)",
    native_debug: "handle| handle_debug(handle)",
    native_close: "handle| close(handle)",
    native_close_async: "handle| close_async(handle)",
    native_update: "handle| update(handle)",
    native_update_async: "handle| update_async(handle)",
    native_handle_id: "handle| id(handle)",
    native_un_handle_id: "handle| tag(id(handle))",
  }.freeze

  FUNCTIONS = {
    notification_handle_new: "_, klass, notification| handle_new(klass, notification)",
    get_capabilities: "_| get_capabilities",
    get_server_information: "_| get_server_information.deconstruct",
    spec_version: "_| spec_version",
    handle_action: "_, id| tag(handle_action(id))",
    set_application: "_, bundle_ident| set_application(bundle_ident)",
    un_set_application: "_, bundle_ident| set_application(bundle_ident)",
    get_bundle_identifier_or_default: "_, app_name| get_bundle_identifier_or_default(app_name)",
    check_bundle: "_| check_bundle",
    request_auth: "_| request_auth",
    request_auth_blocking: "_| request_auth_blocking",
    get_notification_settings: "_| settings_tag(get_notification_settings)",
    get_notification_settings_blocking: "_| settings_tag(get_notification_settings_blocking)",
  }.freeze

  route(Ferro::NotifyRust::Notification, BUILDER)
  route(Ferro::NotifyRust::NotificationHandle, BUILDER.merge(HANDLE))
  route(Ferro::NotifyRust.const_get(:Native).singleton_class, FUNCTIONS)
end
