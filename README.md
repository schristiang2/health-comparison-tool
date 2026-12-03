# Health Compare

[![CI](https://github.com/schristiang2/REPO_NAME/actions/workflows/ci.yml/badge.svg)](https://github.com/schristiang2/REPO_NAME/actions/workflows/ci.yml)

A Rails 8 app that puts the same body metrics from three wearables side by side, **Apple Health, WHOOP and Fitbit**, and measures how closely they agree.

Every device reports resting heart rate, HRV and sleep. They rarely report the same numbers. This app pulls all three into one schema and charts them day by day. For each pair of devices it shows the average difference, the average absolute difference and the correlation.

## How data gets in

| Source | How | Notes |
|---|---|---|
| WHOOP | OAuth 2.0 + WHOOP API v2, synced hourly | Recovery, sleep, cycles (strain), workouts |
| Fitbit | OAuth 2.0 + Google Health API v4, synced hourly | The legacy Fitbit Web API was retired in 2026. Fitbit data now comes through Google Health. |
| Apple Health | Your iPhone's `export.zip` / `export.xml` | Apple Health has no web API. Three ways in: browser upload, a watched drop folder, or a rake task. |

## Architecture

```
WHOOP API ──► Whoop::Sync ─────────┐
Google Health API ► GoogleHealth::Sync ─┤
export.zip ─► AppleHealth::Importer ───┤
                                    ▼
                         HealthData::Recorder   (one write path)
                                    ▼
             metric_samples · sleep_sessions · workouts   (PostgreSQL)
                                    ▼
          Comparisons::DailySeries / SleepSeries / Agreement   (read side)
                                    ▼
                 Dashboard + per-metric charts (Hotwire, Chart.js)
```

- **One shared vocabulary.** `HealthData::METRICS` defines every metric key and its unit. Each source maps onto those keys, so the read side never branches on where a number came from.
- **One write path, idempotent by design.** `HealthData::Recorder` buffers rows and bulk-upserts them with `upsert_all`, keyed on a SHA-256 fingerprint. The fingerprint is built from the source's record ID when the source provides one. Otherwise it's built from the row's identifying fields. Re-importing the same export or re-syncing overlapping days updates rows in place and never duplicates them.
- **Streaming import.** Real Apple Health exports run from 0.5 to 2+ GB. `AppleHealth::ExportReader` streams them with `Nokogiri::XML::Reader`, reading straight out of the zip entry, so memory stays flat whatever the file size.
- **Background work on Sidekiq.** Hourly API syncs and a five-minute drop-folder scan run through `sidekiq-cron`. Each import or sync writes an `ImportRun` with its status and counts, shown on the Sources page.
- **Resilient API clients.** Retries honour `Retry-After` and the providers' rate-limit headers, with injectable backoff so specs never sleep. Tokens refresh on expiry or on a 401. Refreshes run under a row lock, since each WHOOP refresh invalidates the previous token. Tokens are encrypted at rest with Active Record encryption.
- **Query objects for comparisons.** Daily bucketing happens in Postgres, in the app's time zone. Each metric's aggregation is defined in one table: average for rates, sum for steps and energy, latest value for scores.

## Design decisions worth calling out

- **HRV isn't compared across devices.** Apple reports SDNN; WHOOP and Fitbit report RMSSD. They're shown side by side with an explanation, but no agreement statistics are computed between them.
- **Heart rate is downsampled on import.** A watch writes millions of readings a year. Apple heart rate is stored as hourly averages per device, with min, max and reading count in metadata. Fitbit's is stored as a daily rollup.
- **Some numbers are left out instead of being forced to match.** WHOOP's daily energy includes basal burn, so it isn't recorded as "active energy". WHOOP exposes skin temperature but not its baseline, so no delta is derived from it.
- **Sleep is grouped into nights.** Apple writes sleep as many small stage segments. They're grouped per device into sessions. A gap of more than 2 hours starts a new session. Short daytime sessions are marked as naps.
- **Drop-folder safety.** A file is only picked up once it has been unchanged for a minute. It's claimed with an atomic rename before import, then moved to `processed/` or `failed/`.

## Running it

Requirements: Ruby 3.3, PostgreSQL 16, Redis 7.

```bash
cp .env.example .env        # add API credentials (see below)
bin/setup                   # bundle, create and migrate the database
bin/rails db:seed           # optional: 120 days of demo data from all three sources
bin/dev                     # web on :3000 + Sidekiq
```

Or with Docker:

```bash
cp .env.example .env
docker compose up --build   # Postgres, Redis, web, worker
```

The app is single-user and sits behind HTTP basic auth (`APP_USERNAME` / `APP_PASSWORD`).

### Connecting sources

- **WHOOP:** create an app at developer.whoop.com with the redirect URI `APP_BASE_URL/whoop/callback`. Set `WHOOP_CLIENT_ID` / `WHOOP_CLIENT_SECRET`, then click **Connect** on the Sources page.
- **Fitbit:** create a Google Cloud OAuth client with the Google Health API enabled. The redirect URI is `APP_BASE_URL/google_health/callback`. Set `GOOGLE_HEALTH_CLIENT_ID` / `GOOGLE_HEALTH_CLIENT_SECRET`. Your Fitbit account must be linked to Google Health in the Google Health app.
- **Apple Health:** on the iPhone, open Health → profile → *Export All Health Data*. Then use one of:
  - upload the zip at `/imports/new`
  - drop it into `storage/imports/apple_health/`
  - run `bin/rails "health:import[path/to/export.zip]"` (optional `SINCE=2026-01-01`)

## Tests

```bash
bundle exec rspec
bundle exec rubocop
bundle exec brakeman
```

The specs cover every source mapping and its unit conversions, OAuth flows and state checks, token refresh, retries and pagination (WebMock with fixture JSON), idempotent re-imports, sleep grouping, drop-folder handling and the comparison math. CI runs the suite against PostgreSQL 16 on every push.

## Stack

Rails 8 · Ruby 3.3 · PostgreSQL 16 (JSONB) · Sidekiq + sidekiq-cron · Redis · Hotwire (Turbo, Stimulus) · importmap · Chart.js · Faraday · Nokogiri · Active Storage · Active Record encryption · RSpec · WebMock · FactoryBot · RuboCop · Brakeman · Docker · GitHub Actions
