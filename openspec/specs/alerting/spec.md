# alerting Specification

## Purpose
The optional Cockpit alert manager of the project: contact points, preconfigured alert rules, warnings and the destructive-edit documentation.

## Requirements

### Requirement: Optional alert manager
The module SHALL create `scaleway_cockpit_alert_manager.this` only when `alert_manager` is not `null`, in the module project and region, with the given `contact_emails` and `preconfigured_alert_ids`. It SHALL NOT set the deprecated `enable_managed_alerts`.

#### Scenario: Disabled by default
- **WHEN** `alert_manager` is `null`
- **THEN** no alert manager is planned and `alert_manager_url` is `null`

#### Scenario: Enabled with a contact point and a rule
- **WHEN** `alert_manager = { contact_emails = ["ops@example.org"], preconfigured_alert_ids = ["<rule id>"] }`
- **THEN** the alert manager is planned with one contact point and that rule

### Requirement: Contact point validation
Each `contact_emails` entry SHALL be a valid e-mail address and the list SHALL contain no duplicate. Contact points are sent sorted so the read-back order never differs. Every `preconfigured_alert_ids` entry SHALL be non-empty.

#### Scenario: Invalid e-mail
- **WHEN** `contact_emails = ["not-an-email"]`
- **THEN** the plan is rejected asking for valid addresses

#### Scenario: Duplicate e-mail
- **WHEN** `contact_emails = ["a@example.org", "a@example.org"]`
- **THEN** the plan is rejected

#### Scenario: Empty rule id
- **WHEN** `preconfigured_alert_ids = [""]`
- **THEN** the plan is rejected

### Requirement: Alert manager without a contact point is warned
A `check` named `alert_manager_no_contact_point` SHALL warn when `alert_manager` is set and `contact_emails` is empty.

#### Scenario: No contact point
- **WHEN** `alert_manager = {}`
- **THEN** the check warns that alerts would reach nobody

#### Scenario: With a contact point
- **WHEN** `alert_manager = { contact_emails = ["ops@example.org"] }`
- **THEN** the check raises no warning

### Requirement: One alert manager per project and region
The module SHALL document that the alert manager is a singleton of the project and region: creation tolerates an already enabled one (it is adopted) and destruction disables it, so it must be managed from one configuration.

#### Scenario: Output
- **WHEN** the alert manager exists
- **THEN** `alert_manager_url` is the URL read from the API

### Requirement: Destructive alert manager edits are documented
The `alert_manager` input description and the README SHALL state that setting `alert_manager = null` or destroying the module deletes every e-mail contact point of the project and region (not only those created by the module) and disables alerting project-wide.

#### Scenario: Description
- **WHEN** a caller reads the `alert_manager` input description
- **THEN** it names the deletion of every contact point and the project-wide disabling
