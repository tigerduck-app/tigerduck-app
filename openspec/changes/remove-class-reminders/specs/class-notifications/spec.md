# Spec Delta

## Purpose

How the apps tell a student that a class is about to start: the class Live Activity alone, with no
separate reminder notification, and how settings that older apps still send are treated.

## ADDED Requirements

### Requirement: No class reminder notification

The backend SHALL file and send no class reminder push. Class reminders queued before the deploy
SHALL be cancelled when it deploys, so none reaches a device afterwards.

#### Scenario: A reminder queued before the deploy
- **WHEN** a class reminder was queued for 10:10 and the backend that removes reminders deploys at 10:00
- **THEN** no class reminder is delivered at 10:10, and the class Live Activity still starts

#### Scenario: A scan after the deploy
- **WHEN** a user has classes tomorrow and the scheduler runs after the deploy
- **THEN** no class reminder job is filed for any of them

### Requirement: Older apps' class reminder settings are accepted and ignored

A notification settings document that carries a `courses` section SHALL still be stored without an
error, and its values SHALL change nothing the backend sends.

#### Scenario: An Android build before its removal saves its settings
- **WHEN** an app uploads a settings document with `courses.enabled` true and `reminder_offsets_minutes` [10]
- **THEN** the upload succeeds and no class reminder is filed

### Requirement: The apps offer no class reminder setting

The iOS app SHALL show no Class reminders setting, search result or What's New page, SHALL stop
writing the `courses` section of the settings document, and SHALL keep a `courses` section that
another device wrote. Text shown during onboarding and notification setup SHALL not promise class
reminders.

#### Scenario: Searching Settings
- **WHEN** a user searches Settings for 上課提醒 or "class reminder"
- **THEN** no Class reminders entry is listed

#### Scenario: A document written by Android
- **WHEN** iOS syncs a settings document whose `courses` section another device wrote
- **THEN** the section is left as it was
