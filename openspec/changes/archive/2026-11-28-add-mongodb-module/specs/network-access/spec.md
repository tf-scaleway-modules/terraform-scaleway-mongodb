# network-access Specification

## Purpose
Where the instance is reachable: private network attachment by default, public endpoint as an explicit opt-in, and the guards that stop the provider's implicit public endpoint.

## ADDED Requirements

### Requirement: Private network first
`private_network`, when set, SHALL be an object `{ pn_id = string }` (the shape of `scaleway-rdb`) whose `pn_id` is a private network UUID, plain or `region/uuid`, and attaches the instance to it. The module SHALL refuse to plan without `private_network` unless `public_endpoint = true`, because the provider otherwise creates a public endpoint.

#### Scenario: Private network only
- **WHEN** `private_network = { pn_id = <uuid> }` and `public_endpoint` is `false`
- **THEN** the instance is planned with a `private_network` block and no `public_network` block

#### Scenario: No endpoint requested
- **WHEN** `private_network` is null and `public_endpoint` is `false`
- **THEN** the plan is rejected with "attach a private network or set public_endpoint = true."

#### Scenario: Invalid private network id
- **WHEN** `private_network = { pn_id = "pn" }`
- **THEN** the plan is rejected with "private_network.pn_id must be a UUID, optionally prefixed by the region (fr-par/uuid)."

### Requirement: Public endpoint opt-in
`public_endpoint` SHALL default to `false`. When `true` the instance gets a `public_network` block, alone or together with the private network. TLS is always enabled on the endpoint and the certificate is exposed by `instance_certificate`.

#### Scenario: Public and private
- **WHEN** `private_network` is set and `public_endpoint = true`
- **THEN** the instance is planned with both blocks

#### Scenario: Public only
- **WHEN** `private_network` is null and `public_endpoint = true`
- **THEN** the instance is planned with only the `public_network` block

### Requirement: Public endpoint warning
The check `public_endpoint_enabled` SHALL warn at every plan while `public_endpoint = true`, because neither the provider nor the API offers an IP allow-list or any ACL on the endpoint (no such argument exists in the `scaleway_mongodb_instance` schema of provider 2.93.0); protection is TLS and the password only.

#### Scenario: Public endpoint
- **WHEN** `public_endpoint = true`
- **THEN** the plan succeeds and the check warns "public_endpoint exposes the instance on the Internet and MongoDB offers no IP allow-list: protection is TLS and the password only. Prefer a private network."

#### Scenario: Private instance
- **WHEN** `public_endpoint = false`
- **THEN** the check does not warn

### Requirement: Public endpoint is a creation-time setting
The provider only applies `public_network` at creation. The check `public_endpoint_matches_instance` SHALL warn when `public_endpoint` differs from what the instance has; when the input is `false` and the instance is public the message SHALL say plainly that the instance is STILL PUBLIC and must be replaced to close the endpoint.

#### Scenario: Public endpoint removed from the configuration
- **WHEN** an instance created with `public_endpoint = true` is planned again with `public_endpoint = false`
- **THEN** the plan succeeds and the check warns "The instance is STILL PUBLIC: public_endpoint = false does not close the endpoint of an existing instance. Replace the instance (tofu apply -replace=...) to remove the public endpoint."

#### Scenario: Public endpoint added to the configuration
- **WHEN** an instance created with `public_endpoint = false` is planned again with `public_endpoint = true`
- **THEN** the check warns "The instance has no public endpoint and the provider cannot add one: replace the instance to expose it publicly."

#### Scenario: Matching endpoint
- **WHEN** `public_endpoint` equals what the instance has
- **THEN** the check does not warn

### Requirement: Changing the private network
Changing `private_network.pn_id` SHALL be applied in place by the provider (the private endpoint is deleted and recreated, a short connection interruption).

#### Scenario: New private network
- **WHEN** `private_network.pn_id` changes
- **THEN** the plan shows an in-place update of the instance
