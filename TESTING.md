# Testing

Two suites: unit tests that never contact Scaleway, and an integration run that applies the module to a real Scaleway project. Run the cheap checks first.

## Format, lint, validate

```sh
tofu fmt -check -recursive
tflint --init && tflint --recursive
tofu init -backend=false && tofu validate
for d in examples/*/ tests/integration/; do (cd "$d" && tofu init -backend=false && tofu validate); done
```

`pre-commit run -a` runs these hooks plus terraform-docs (README tables); `mise run scan` runs trivy as CI does.

## Unit tests

```sh
mise run test     # tofu test
```

`tests/main.tftest.hcl` uses `mock_provider "scaleway"`, so it needs no account, no key and no network beyond `tofu init`. It covers:

- the resources and endpoints planned for private, public and combined access, the defaults (schedule 24 h / 7 days, `sbs_5k`), the write-only password arguments (`password_wo_version` set, `password` null), restore from a snapshot, users with roles and manual snapshots;
- the outputs on the mock provider;
- one rejected-input run per `validation` block of `variables.tf`, each input valid except for the rule under test;
- one run per precondition and per `check` block of `checks.tf` (`expect_failures`), and a clean configuration that raises no check.

The warning `public_endpoint_matches_instance` ("the instance is STILL PUBLIC") compares the input with the endpoint the provider keeps in state; the mock provider recomputes that block from the configuration, so the integration run covers it against the real provider.

CI runs the suite in the `validate-opentofu` job of `.github/workflows/ci.yml` and `release.yml`.

## Integration tests

`tests/integration/` applies the module to a real Scaleway project in `fr-par`. `tests/integration/run.sh` is run by `mise run test-integration` and by the GitHub workflow `.github/workflows/integration.yml`, never by the unit suite.

| Mode | Keys | What it proves |
|------|------|----------------|
| `owner` | `SCW_ACCESS_KEY`, `SCW_SECRET_KEY`, `SCW_DEFAULT_PROJECT_ID` | Plan output, plan JSON and the unpacked plan file (every member of the zip is searched) hold none of the two random passwords; apply; the state holds none either; with the `scw` CLI the instance is `ready` with version, node type and number and the 24 h / 7 days schedule, the user `app` has `read_write` on `app`, the manual snapshot exists with its expiry; the SRV record of the endpoint resolves and the TLS handshake with its target verifies against `instance_certificate`; with `mongosh` installed, an authenticated ping over `mongodb+srv` and a write as `app` in `app` (through `tests/integration/ping.js`, which reads the host and credentials from the environment, never from argv); the second plan is empty; `public_endpoint = false` on the public instance warns that it is STILL PUBLIC; **restore step**: a second instance is created from the manual snapshot, is `ready` with the same version, accepts the admin credentials of the source, and its plan is empty; destroy, then a listing by prefix shows nothing left. |
| `least` | `SCW_ACCESS_KEY_LEAST`, `SCW_SECRET_KEY_LEAST` (permission sets of [SECURITY.md](SECURITY.md)); skipped when unset | The same run with a key restricted to `MongoDBFullAccess` and `PrivateNetworksFullAccess` |

Every run uses the name prefix `tfmod-mongodb-it-<suffix>` (`RUN_SUFFIX`, the GitHub run id in CI, or the epoch), tags `purpose=module-test`, and a state outside the repository. Cleanup runs on exit, interruption and failure; the resources carrying the prefix are only listed, never deleted by prefix. If a destroy fails, `run.sh` keeps the work directory with the state, prints its path and the leftovers, and exits non-zero.

A saved plan file may contain write-only values in Scaleway provider private data on other modules; this module's plan file was found clean, but treat plan files as secrets, never persist or upload them. State and plan JSON stay clean.

### Public exposure window

MongoDB offers no IP allow-list, and the fixture instance has a public endpoint so that the TLS handshake and ping can run from the machine of the test. The endpoint is exposed from the creation of the instance until the destroy, about 20 to 30 minutes (longer with the restore step: the restored instance is public too). It is protected by TLS and by random passwords of 32 characters, on a database that holds one smoke document. Do not reuse the fixture with real data.

### Costs

Smallest sizes only: `MGDB-PLAY2-NANO`, one node, a 5 GB `sbs_5k` volume, one snapshot, two instance lifetimes (original and restored). Instances are billed hourly; a full run took about 25 to 30 minutes in practice (apply 7 to 9 minutes, restore 5 minutes, destroy under 2 minutes), which costs a few euro cents (see the Scaleway price list). Nothing is left running after the run.

### Running locally

Credentials come from the environment (for example `mise.local.toml`, which is gitignored, or your secret store); they are never passed as arguments:

```sh
mise run test-integration
```

`MODE=owner tests/integration/run.sh` runs a single mode. `mongosh` is pinned in `mise.toml`; without it the ping is skipped with a message.

### In CI

The workflow needs `SCW_ACCESS_KEY`, `SCW_SECRET_KEY` and `SCW_DEFAULT_PROJECT_ID` (and optionally the `*_LEAST` pair) as **environment secrets** of the GitHub environment `scaleway-sandbox` (Settings > Environments), with the environment secrets `SCW_ACCESS_KEY`, `SCW_SECRET_KEY` and `SCW_DEFAULT_PROJECT_ID` (and optionally `SCW_ACCESS_KEY_LEAST` and `SCW_SECRET_KEY_LEAST`), deployment branches and tags restricted to `main` and `v*` tags, pointing at a dedicated sandbox project, so that no other job receives them; a maintainer creates them, this repository does not. The job declares `environment: scaleway-sandbox`. Without the owner keys it shows the test job as skipped, with a `SKIPPED` warning. It runs on release tags, pushes to `main` that change `*.tf` or `tests/`, the weekly schedule and manual dispatch, **never on pull requests**, one run at a time (`concurrency: scaleway-sandbox`), with a 60 minute timeout.

## Examples

`examples/complete` is applied against a real account before a release (apply, empty second plan, destroy); the [README](README.md) compatibility table records which scenarios ran on which versions.
