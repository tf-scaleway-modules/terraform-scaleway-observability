# data-sources Specification

## Purpose
Custom metrics, logs and traces data sources, retention and replacement behaviour.

## Requirements

### Requirement: Custom data sources
The module SHALL create one `scaleway_cockpit_source` per entry of `data_sources`, named `coalesce(name, "<name>-<key>")`, of the given `type`, with the given `retention_days`, in the module project and region.

#### Scenario: A metrics and a logs source
- **WHEN** `data_sources = { m = { type = "metrics", retention_days = 31 }, l = { type = "logs", retention_days = 7 } }` and `name = "obs"`
- **THEN** two sources named `obs-m` (metrics, 31 days) and `obs-l` (logs, 7 days) are planned

#### Scenario: Explicit name
- **WHEN** an entry sets `name = "custom"`
- **THEN** the source is named `custom`

### Requirement: Data source validation
Keys SHALL match `^[a-z][a-z0-9-]{0,30}[a-z0-9]?$`. `type` SHALL be `metrics`, `logs` or `traces`. `retention_days` SHALL be an integer from 1 to 1825.

#### Scenario: Unknown type
- **WHEN** an entry has `type = "profiles"`
- **THEN** the plan is rejected listing `metrics`, `logs`, `traces`

#### Scenario: Retention out of range
- **WHEN** an entry has `retention_days = 0` or `2000`
- **THEN** the plan is rejected naming the 1 to 1825 bound

#### Scenario: Fractional retention
- **WHEN** an entry has `retention_days = 7.5`
- **THEN** the plan is rejected asking for a whole number

#### Scenario: Invalid key
- **WHEN** a key is `"Logs_1"`
- **THEN** the plan is rejected with the key pattern

### Requirement: Retention changes in place, renames never destroy data
`retention_days` SHALL be updated in place. A change of the computed name of an existing source SHALL NOT replace it (`lifecycle.ignore_changes = [name]`), because a replacement drops the stored data; a deliberate rename or a `type` change replaces the source and is documented in the README.

#### Scenario: Module name edited
- **WHEN** `name` changes from `obs` to `obs2` and the sources already exist
- **THEN** the plan shows no change on the data sources

#### Scenario: Explicit name edited later
- **WHEN** an entry's explicit `name` changes after creation
- **THEN** the plan shows no change either (`ignore_changes` covers every later name), and a rename needs `-replace`

#### Scenario: Retention edited
- **WHEN** `retention_days` of a source changes from 7 to 14
- **THEN** the plan shows an in-place update

### Requirement: Data source outputs
The output `data_sources` SHALL be a map keyed like the input with `id`, `name`, `type`, `retention_days`, `url` and `push_url`.

#### Scenario: Push endpoint
- **WHEN** a logs source exists
- **THEN** `data_sources["l"].push_url` is the push URL of the source

### Requirement: Irreversible edits are documented
The `data_sources` input description and the README SHALL state that lowering `retention_days` drops older data irreversibly, that `ignore_changes = [name]` also ignores a later explicit `name`, and that a `type` change or `-replace` drops the stored data.

#### Scenario: Description
- **WHEN** a caller reads the `data_sources` input description
- **THEN** it names the three irreversible effects
