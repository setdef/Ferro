// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! mac-usernotifications's errors and settings, with `preview-macos-un`, as
//! Ruby holds them: by the names of their variants.

use notify_rust::error::MacOsError;

/// The six names of `NotificationSettings`'s fields' values, in order
/// (mac-usernotifications `src/settings.rs:70-84`).
#[must_use]
pub fn settings_names(settings: mac_usernotifications::NotificationSettings) -> [String; 6] {
    [
        format!("{:?}", settings.authorization_status),
        format!("{:?}", settings.alert_enabled),
        format!("{:?}", settings.badge_enabled),
        format!("{:?}", settings.sound_enabled),
        format!("{:?}", settings.lock_screen_enabled),
        format!("{:?}", settings.notification_center_enabled),
    ]
}

/// mac-usernotifications's error of variant `name`, as a Ruby-made
/// `MacOsError` stands for it.
///
/// Each variant holds nothing a Ruby value stands for,
/// `ResponseDeliveryInterupted` futures-channel's `Canceled`,
/// a unit struct (mac-usernotifications `src/error.rs:1-20`). `None` for a
/// name that is no variant, such as the base class's.
#[must_use]
pub fn mac_os_error_named(name: &str) -> Option<MacOsError> {
    Some(match name {
        "NoBundleIdentifier" => MacOsError::NoBundleIdentifier,
        "NotificationRejected" => MacOsError::NotificationRejected,
        "ResponseDeliveryInterupted" => {
            // A receiver whose sender is gone reports `Canceled`, the unit
            // struct this variant holds.
            let (sender, mut receiver) = un_futures_channel::oneshot::channel::<()>();
            drop(sender);
            MacOsError::from(receiver.try_recv().err()?)
        }
        "MainThreadNotRunning" => MacOsError::MainThreadNotRunning,
        _ => return None,
    })
}

// SPDX-SnippetBegin
// SPDX-SnippetCopyrightText: 2017 Hendrik Sollich
// SPDX-License-Identifier: MIT OR Apache-2.0
// SPDX-SnippetComment: mac-usernotifications 0.3.1's error and settings
//   variants and their Display and derived Debug texts (src/error.rs:1-20,
//   src/settings.rs:1-84, src/interrupt.rs:7-20), which these tests pin

#[cfg(test)]
mod tests {
    use super::{mac_os_error_named, settings_names};
    use notify_rust::error::MacOsError;

    #[test]
    fn each_error_variant_keeps_its_display_and_debug_text() {
        let cases = [
            (
                "NoBundleIdentifier",
                "No bundle identifier found. UNUserNotificationCenter requires a valid .app bundle.",
                "NoBundleIdentifier",
            ),
            (
                "NotificationRejected",
                "macOS rejected the notification request",
                "NotificationRejected",
            ),
            (
                "ResponseDeliveryInterupted",
                "Response delivery was interrupted",
                "ResponseDeliveryInterupted(Canceled)",
            ),
            (
                "MainThreadNotRunning",
                "Mainthread not running",
                "MainThreadNotRunning",
            ),
        ];
        for (name, display, debug) in cases {
            let failure = mac_os_error_named(name).expect(name);
            assert_eq!(failure.to_string(), display);
            assert_eq!(format!("{failure:?}"), debug);
        }
        assert!(mac_os_error_named("MacOsError").is_none());
        assert_eq!(
            mac_os_error_named("MainThreadNotRunning"),
            Some(MacOsError::MainThreadNotRunning)
        );
    }

    #[test]
    fn settings_debug_as_mac_usernotifications_derives() {
        use mac_usernotifications::{
            AuthorizationStatus, NotificationSettingStatus, NotificationSettings,
        };

        let settings = NotificationSettings {
            authorization_status: AuthorizationStatus::Denied,
            alert_enabled: NotificationSettingStatus::Enabled,
            badge_enabled: NotificationSettingStatus::NotSupported,
            sound_enabled: NotificationSettingStatus::Enabled,
            lock_screen_enabled: NotificationSettingStatus::Disabled,
            notification_center_enabled: NotificationSettingStatus::Unknown,
        };
        assert_eq!(
            settings_names(settings),
            [
                "Denied",
                "Enabled",
                "NotSupported",
                "Enabled",
                "Disabled",
                "Unknown"
            ]
        );
        assert_eq!(
            format!("{settings:?}"),
            "NotificationSettings { authorization_status: Denied, alert_enabled: Enabled, \
             badge_enabled: NotSupported, sound_enabled: Enabled, lock_screen_enabled: Disabled, \
             notification_center_enabled: Unknown }"
        );
    }
}

// SPDX-SnippetEnd
