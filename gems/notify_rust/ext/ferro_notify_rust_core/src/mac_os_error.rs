// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! mac-notification-sys's errors, as Ruby's `MacOsError` classes hold them.

/// An `ApplicationError`'s variant name and the bundle identifier it holds.
#[must_use]
pub const fn application_parts(
    error: &notify_rust::error::ApplicationError,
) -> (&'static str, &str) {
    use notify_rust::error::ApplicationError;

    match error {
        ApplicationError::AlreadySet(name) => ("AlreadySet", name.as_str()),
        ApplicationError::CouldNotSet(name) => ("CouldNotSet", name.as_str()),
    }
}

/// A `NotificationError`'s variant name.
#[must_use]
pub const fn notification_leaf(error: &notify_rust::error::NotificationError) -> &'static str {
    use notify_rust::error::NotificationError;

    match error {
        NotificationError::ScheduleInThePast => "ScheduleInThePast",
        NotificationError::UnableToSchedule => "UnableToSchedule",
        NotificationError::UnableToDeliver => "UnableToDeliver",
    }
}

/// The mac-notification-sys error a Ruby `MacOsError`, `ApplicationError`,
/// or `NotificationError` stands for, as its `Debug` text.
///
/// `outer` names the `MacOsError` variant, or is `None` for an inner error alone. `None`
/// for a name mac-notification-sys has no variant of, such as the base
/// classes'.
#[must_use]
pub fn mac_os_error_text(outer: Option<&str>, leaf: &str, name: Option<&str>) -> Option<String> {
    use notify_rust::error::{ApplicationError, MacOsError, NotificationError};

    let application = || match leaf {
        "AlreadySet" => Some(ApplicationError::AlreadySet(
            name.unwrap_or_default().to_owned(),
        )),
        "CouldNotSet" => Some(ApplicationError::CouldNotSet(
            name.unwrap_or_default().to_owned(),
        )),
        _ => None,
    };
    let notification = || match leaf {
        "ScheduleInThePast" => Some(NotificationError::ScheduleInThePast),
        "UnableToSchedule" => Some(NotificationError::UnableToSchedule),
        "UnableToDeliver" => Some(NotificationError::UnableToDeliver),
        _ => None,
    };
    match outer {
        Some("Application") => application().map(|inner| format!("{:?}", MacOsError::from(inner))),
        Some("Notification") => {
            notification().map(|inner| format!("{:?}", MacOsError::from(inner)))
        }
        Some(_) => None,
        None => application()
            .map(|inner| format!("{inner:?}"))
            .or_else(|| notification().map(|inner| format!("{inner:?}"))),
    }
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
