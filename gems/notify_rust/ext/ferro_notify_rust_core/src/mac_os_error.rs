// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! mac-notification-sys's errors, as Ruby's `MacOsError` classes hold them.

use notify_rust::error::{ApplicationError, MacOsError, NotificationError};

/// An `ApplicationError`'s variant name and the bundle identifier it holds.
#[must_use]
pub const fn application_parts(error: &ApplicationError) -> (&'static str, &str) {
    match error {
        ApplicationError::AlreadySet(name) => ("AlreadySet", name.as_str()),
        ApplicationError::CouldNotSet(name) => ("CouldNotSet", name.as_str()),
    }
}

/// A `NotificationError`'s variant name.
#[must_use]
pub const fn notification_leaf(error: &NotificationError) -> &'static str {
    match error {
        NotificationError::ScheduleInThePast => "ScheduleInThePast",
        NotificationError::UnableToSchedule => "UnableToSchedule",
        NotificationError::UnableToDeliver => "UnableToDeliver",
    }
}

/// The `ApplicationError` of the variant `leaf` that holds `name`, or `None` for
/// a name mac-notification-sys has no variant of, such as the base class's.
#[must_use]
pub fn application_error(leaf: &str, name: &str) -> Option<ApplicationError> {
    match leaf {
        "AlreadySet" => Some(ApplicationError::AlreadySet(name.to_owned())),
        "CouldNotSet" => Some(ApplicationError::CouldNotSet(name.to_owned())),
        _ => None,
    }
}

/// The `NotificationError` of the variant `leaf`, or `None` as
/// [`application_error`] has it.
#[must_use]
pub fn notification_error(leaf: &str) -> Option<NotificationError> {
    match leaf {
        "ScheduleInThePast" => Some(NotificationError::ScheduleInThePast),
        "UnableToSchedule" => Some(NotificationError::UnableToSchedule),
        "UnableToDeliver" => Some(NotificationError::UnableToDeliver),
        _ => None,
    }
}

/// The `MacOsError` of the variant `outer` around the inner error that `leaf`
/// and `name` stand for, or `None` as [`application_error`] has it.
#[must_use]
pub fn mac_os_error(outer: &str, leaf: &str, name: &str) -> Option<MacOsError> {
    match outer {
        "Application" => application_error(leaf, name).map(MacOsError::from),
        "Notification" => notification_error(leaf).map(MacOsError::from),
        _ => None,
    }
}

/// The `Debug` text of the mac-notification-sys error a Ruby `MacOsError`,
/// `ApplicationError`, or `NotificationError` stands for.
///
/// `outer` names the `MacOsError` variant, or is `None` for an inner error
/// alone.
#[must_use]
pub fn mac_os_error_text(outer: Option<&str>, leaf: &str, name: Option<&str>) -> Option<String> {
    let name = name.unwrap_or_default();
    if let Some(outer) = outer {
        return mac_os_error(outer, leaf, name).map(|error| format!("{error:?}"));
    }
    application_error(leaf, name)
        .map(|error| format!("{error:?}"))
        .or_else(|| notification_error(leaf).map(|error| format!("{error:?}")))
}

// SPDX-SnippetBegin
// SPDX-SnippetCopyrightText: Felix Döring <development@felixdoering.com>, Hendrik Sollich <hendrik@hoodie.de>
// SPDX-License-Identifier: MIT OR Apache-2.0
// SPDX-SnippetComment: mac-notification-sys 0.6.15's error variants and
//   their derived Debug texts (src/error.rs:9-79), which these tests pin

#[cfg(test)]
mod tests {
    use super::{application_parts, mac_os_error_text, notification_leaf};
    use notify_rust::error::{ApplicationError, NotificationError};

    #[test]
    fn set_applications_errors_keep_their_name_as_it_is() {
        let quoted = ApplicationError::CouldNotSet("it's".into());
        assert_eq!(application_parts(&quoted), ("CouldNotSet", "it's"));
        assert_eq!(
            application_parts(&ApplicationError::AlreadySet("a.b".into())),
            ("AlreadySet", "a.b")
        );
    }

    #[test]
    fn each_notification_error_keeps_its_own_name() {
        assert_eq!(
            notification_leaf(&NotificationError::ScheduleInThePast),
            "ScheduleInThePast"
        );
        assert_eq!(
            notification_leaf(&NotificationError::UnableToSchedule),
            "UnableToSchedule"
        );
        assert_eq!(
            notification_leaf(&NotificationError::UnableToDeliver),
            "UnableToDeliver"
        );
    }

    #[test]
    fn each_error_debugs_as_mac_notification_sys_derives() {
        let text = mac_os_error_text;
        assert_eq!(
            text(Some("Application"), "AlreadySet", Some("a.b")).as_deref(),
            Some(r#"Application(AlreadySet("a.b"))"#)
        );
        assert_eq!(
            text(Some("Notification"), "ScheduleInThePast", None).as_deref(),
            Some("Notification(ScheduleInThePast)")
        );
        assert_eq!(
            text(None, "CouldNotSet", Some("it's")).as_deref(),
            Some(r#"CouldNotSet("it's")"#)
        );
        assert_eq!(
            text(None, "UnableToSchedule", None).as_deref(),
            Some("UnableToSchedule")
        );
        assert_eq!(
            text(None, "UnableToDeliver", None).as_deref(),
            Some("UnableToDeliver")
        );
        assert_eq!(text(Some("MacOsError"), "NilClass", None), None);
        assert_eq!(text(None, "ApplicationError", Some("x")), None);
        assert_eq!(text(Some("Application"), "UnableToDeliver", None), None);
    }
}

// SPDX-SnippetEnd
