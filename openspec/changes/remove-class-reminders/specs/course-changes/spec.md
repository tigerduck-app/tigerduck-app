# Spec Delta

## MODIFIED Requirements

### Requirement: Online class in pushes

When a meeting has an `online` change, a class Live Activity start SHALL show
`course_change_online` in the receiving device's language where the room was.

#### Scenario: Online class Live Activity in English
- **WHEN** a class Live Activity start is sent for an online meeting to a device set to English
- **THEN** its location reads Online

## ADDED Requirements

### Requirement: Assessment in class Live Activity starts

When a meeting has an `assessment`, a class Live Activity start SHALL say that the class is an
assessment. A `cancelled` change SHALL still drop the start.

#### Scenario: Live Activity for an exam
- **WHEN** a class Live Activity start is sent for a meeting with an assessment 期中考
- **THEN** it says the class is an assessment

#### Scenario: Cancelled exam meeting
- **WHEN** a meeting has an assessment and a `cancelled` change
- **THEN** no class Live Activity start is sent for it

## REMOVED Requirements

### Requirement: Assessment in pushes

**Reason**: Class reminders are removed; the Live Activity half is kept as "Assessment in class Live
Activity starts".
**Migration**: None; the backend cancels queued reminders when it deploys.
