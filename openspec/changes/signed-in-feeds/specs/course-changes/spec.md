# Spec Delta

## MODIFIED Requirements

### Requirement: ETag by kinds

The feed's ETag SHALL differ between requests that list different kinds.

#### Scenario: Upgrade keeps no stale copy
- **WHEN** a client sends the ETag of a response without `kinds` in `If-None-Match` on a request
  with `kinds=assessment,online`
- **THEN** the response is 200 with everything that request asks for, the whole term or the listed
  courses' changes, not 304
