# Simple Drive

[![CI](https://github.com/YOUR_GITHUB_USERNAME/simple_drive/actions/workflows/ci.yml/badge.svg)](https://github.com/YOUR_GITHUB_USERNAME/simple_drive/actions/workflows/ci.yml)

A Ruby on Rails API for storing and retrieving blobs of data by id. One HTTP interface sits in front of four interchangeable storage backends:

| Backend    | Where the bytes go                                                   |
|------------|----------------------------------------------------------------------|
| `s3`       | Any S3-compatible service (AWS S3, MinIO, ...), using **plain Net::HTTP with a hand-written AWS Signature V4**. No S3 library. |
| `database` | A dedicated `blob_data` table, separate from the metadata table      |
| `local`    | Files in a directory on the server                                   |
| `ftp`      | Files on an FTP server (bonus)                                       |

A `blobs` table records metadata for every blob (id, size, backend, created_at). It never stores the data itself.

See [DESIGN.md](DESIGN.md) for the architecture and how the S3 request signing works.

---

## Setup

Tested on Ubuntu (WSL2) with Ruby 3.4.13, Rails 8.1 and SQLite.

### 1. Ruby (rbenv)

```bash
# Libraries needed to compile Ruby
sudo apt update
sudo apt install -y build-essential libssl-dev libyaml-dev zlib1g-dev libffi-dev libreadline-dev libgmp-dev

# rbenv + ruby-build
git clone https://github.com/rbenv/rbenv.git ~/.rbenv
git clone https://github.com/rbenv/ruby-build.git ~/.rbenv/plugins/ruby-build
echo 'export PATH="$HOME/.rbenv/bin:$PATH"' >> ~/.bashrc
echo 'eval "$(rbenv init - bash)"' >> ~/.bashrc
exec bash

# Ruby version from .ruby-version
cd simple_drive
rbenv install        # installs 3.4.13
```

### 2. The app

```bash
bundle install
cp .env.example .env          # then edit .env (see Configuration)
bin/rails db:prepare          # creates the SQLite database and tables
bin/rails server              # http://localhost:3000
```

### 3. MinIO and FTP for local testing (optional)

```bash
docker compose up -d
```

This starts:
- **MinIO** (S3-compatible) on `http://localhost:9000` (web console on `:9001`), and creates the `simple-drive` bucket.
- **FTP** (`delfer/alpine-ftp-server`) on `localhost:21`, passive ports `21000-21010`.

The credentials come from `.env`. The defaults (`minioadmin`, `ftpuser`/`ftppass`) are for local development only.

---

## Configuration

All settings are environment variables. In development and test they are loaded from `.env` (git-ignored; `.env.example` lists every setting). Secrets are never committed.

### Authentication

| Variable    | Description |
|-------------|-------------|
| `API_TOKEN` | The bearer token clients must send. Falls back to `api_token` in Rails encrypted credentials (`bin/rails credentials:edit`). If neither is set, **every request is rejected**. |

Generate a token:

```bash
ruby -rsecurerandom -e 'puts SecureRandom.hex(32)'
```

### Choosing a backend

| Variable          | Values                                  | Default |
|-------------------|-----------------------------------------|---------|
| `STORAGE_BACKEND` | `s3`, `database`, `local`, `ftp`        | `local` |

Each blob records which backend stored it, so blobs saved before a change of `STORAGE_BACKEND` can still be read, as long as that backend is still configured.

### Per-backend settings

**local**

| Variable             | Example                     | Notes |
|----------------------|-----------------------------|-------|
| `LOCAL_STORAGE_PATH` | `/home/john/server_storage` | The only setting. Relative paths are resolved from the app root. Created if missing. |

**database**

| Variable         | Example                                  | Notes |
|------------------|------------------------------------------|-------|
| `DB_STORAGE_URL` | `sqlite3:storage/blob_storage.sqlite3`   | Optional. **Blank (default):** bytes go to the `blob_data` table in the app's own database. **Set:** `blob_data` lives in that separate database instead. |

When `DB_STORAGE_URL` is set, `config/database.yml` adds a second database named `blob_storage`, and `BlobStorageRecord` connects to it using Rails' multiple-database support (`connects_to`). Create its table once:

```bash
DB_STORAGE_URL=sqlite3:storage/blob_storage.sqlite3 bin/rails db:prepare   # or put it in .env
```

The URL can point at any database Rails supports. For PostgreSQL or MySQL, add the `pg` or `mysql2` gem. Either way, the `blobs` metadata table always stays in the app database.

**s3**

| Variable               | Example                                                     |
|------------------------|-------------------------------------------------------------|
| `S3_ENDPOINT`          | `http://localhost:9000` (MinIO) or `https://s3.eu-central-1.amazonaws.com` |
| `S3_BUCKET`            | `simple-drive` (must already exist)                         |
| `S3_REGION`            | `us-east-1` (default). Part of the signature; must match the bucket's region on AWS |
| `S3_ACCESS_KEY_ID`     | access key                                                  |
| `S3_SECRET_ACCESS_KEY` | secret key                                                  |

Requests use path-style URLs: `<endpoint>/<bucket>/<key>`.

**ftp**

| Variable        | Example     | Notes |
|-----------------|-------------|-------|
| `FTP_HOST`      | `localhost` | |
| `FTP_PORT`      | `21`        | default 21 |
| `FTP_USER`      | `ftpuser`   | |
| `FTP_PASSWORD`  | `ftppass`   | |
| `FTP_DIRECTORY` | `/blobs`    | optional; blank = the user's login directory |

Passive mode, binary transfers.

---

## API

Every request needs `Authorization: Bearer <API_TOKEN>`.

### `POST /v1/blobs`: store a blob

```json
{ "id": "any_valid_string_or_identifier", "data": "SGVsbG8gU2ltcGxlIFN0b3JhZ2UgV29ybGQh" }
```

- `id`: any non-empty string up to 1024 bytes: a UUID, a name, a path like `photos/2023/cat.png`.
- `data`: standard Base64 with padding (RFC 4648). Decoding is **strict**: invalid characters, missing padding or embedded newlines are rejected.

`201 Created`:

```json
{ "id": "any_valid_string_or_identifier", "size": "27", "created_at": "2023-01-22T21:37:55Z" }
```

### `GET /v1/blobs/<id>`: retrieve a blob

Ids may contain slashes (`GET /v1/blobs/photos/2023/cat.png`). Other characters that are special in URLs (space, `?`, `#`, `%`) must be percent-encoded.

`200 OK`, in the brief's format:

```json
{
  "id": "any_valid_string_or_identifier",
  "data": "SGVsbG8gU2ltcGxlIFN0b3JhZ2UgV29ybGQh",
  "size": "27",
  "created_at": "2023-01-22T21:37:55Z"
}
```

`size` is the number of decoded bytes, returned as a string as in the brief's example. `created_at` is UTC, ISO 8601.

### Errors

Errors are JSON: `{ "error": "message" }`.

| Status | When |
|--------|------|
| 400 | Body is not valid JSON |
| 401 | Missing, wrong or non-Bearer token (also sends `WWW-Authenticate: Bearer`) |
| 404 | No blob with that id |
| 409 | A blob with that id already exists (the existing blob is not changed) |
| 422 | `data` is not valid Base64, or `id`/`data` is missing, not a string, or `id` is too long |
| 500 | Storage misconfigured (e.g. unknown `STORAGE_BACKEND`, missing setting) |
| 502 | The storage backend failed (unreachable, rejected the request, data missing). Details are logged, not returned. |

### curl examples

```bash
TOKEN=$(grep ^API_TOKEN .env | cut -d= -f2)

# Store
curl -i -X POST http://localhost:3000/v1/blobs \
  -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" \
  -d '{"id": "docs/hello.txt", "data": "SGVsbG8gU2ltcGxlIFN0b3JhZ2UgV29ybGQh"}'

# Store a file
curl -X POST http://localhost:3000/v1/blobs \
  -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" \
  -d "{\"id\": \"images/logo.png\", \"data\": \"$(base64 -w0 logo.png)\"}"

# Retrieve
curl -H "Authorization: Bearer $TOKEN" http://localhost:3000/v1/blobs/docs/hello.txt

# Retrieve and decode back to the original bytes
curl -s -H "Authorization: Bearer $TOKEN" http://localhost:3000/v1/blobs/images/logo.png \
  | ruby -rjson -rbase64 -e 'print Base64.strict_decode64(JSON.parse($stdin.read)["data"])' > logo-copy.png

# Errors
curl -i http://localhost:3000/v1/blobs/docs/hello.txt                                    # 401
curl -i -H "Authorization: Bearer $TOKEN" http://localhost:3000/v1/blobs/nope            # 404
curl -i -X POST http://localhost:3000/v1/blobs -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" -d '{"id": "x", "data": "not base64!"}'            # 422
```

---

## Running the tests

```bash
bin/rails test                  # unit + request tests (no network needed)
```

| Suite | What it covers |
|-------|----------------|
| `test/services/storage/*_adapter_test.rb` | Each adapter. All four pass the same **shared contract** (`test/support/storage_adapter_contract.rb`): round trip, binary safety, unusual ids, missing blob → `NotFoundError`. |
| `test/services/storage/s3/signer_test.rb` | SigV4 signer, checked against the **example requests and signatures published by AWS**. |
| `test/services/storage/s3_adapter_test.rb` | S3 adapter against a WebMock fake S3 that verifies each request's signature. |
| `test/integration/blobs_api_test.rb` | Both endpoints: the brief's exact response format, path ids, 400/401/404/409/422/500/502, auth, rollback when storage fails. |
| `test/services/storage/database_adapter_separate_db_test.rb` | Boots the app with `DB_STORAGE_URL` set and checks, by reading the SQLite file directly, that bytes land in the separate database and not the app database. |
| `test/services/storage_test.rb`, `test/models/` | Backend selection, interface conformance, metadata model. |

**Live tests** run against the real MinIO and FTP servers. They are skipped unless `LIVE_TESTS=1` is set:

```bash
docker compose up -d
LIVE_TESTS=1 bin/rails test test/live
```

They run the adapter contract on MinIO and FTP, and a full HTTP round trip through each of the four backends.

Linting and security scans: `bin/rubocop`, `bin/brakeman`.

**CI:** GitHub Actions (`.github/workflows/ci.yml`) runs `bin/rails test` (without the live tests) and `bin/rubocop` on every push and pull request.

---

## Design decisions

Full details are in [DESIGN.md](DESIGN.md).

- **One interface, four adapters.** `Storage::Adapter` defines `store(id, data)` and `retrieve(id)`. `Storage.adapter` builds the configured backend. The controller and `BlobService` never know which backend they are using. Adding a backend means one class and one line in `Storage::ADAPTERS`.
- **Adapters work in bytes; Base64 stays at the HTTP edge.** The controller decodes and encodes, and the storage layer never sees Base64.
- **No orphan metadata.** The metadata row and the write to storage happen in one transaction: if storing fails, the row is rolled back. The row is inserted first, so the primary key rejects a duplicate id *before* anything is written, and an existing blob can never be overwritten, even by concurrent requests.
- **Ids never become paths.** Local, FTP and S3 name objects by `SHA-256(id)`. An id like `../../etc/passwd` cannot escape the storage directory, and ids that S3 servers reject (MinIO refuses keys with `..` or `//`) still work. The real id lives in the `blobs` table.
- **S3 without an S3 library.** Net::HTTP plus `Storage::S3::Signer`, a from-scratch SigV4 implementation tested against AWS's published examples. Not even Active Storage is in the bundle: the Gemfile lists only the Rails frameworks the app loads.
- **Simple, safe auth.** A single bearer token from ENV or credentials, checked with Rails' `authenticate_or_request_with_http_token` and compared in constant time on SHA-256 digests. No token configured means nobody gets in.
- **Reads follow the data.** A blob is read from the backend recorded in its row, so changing `STORAGE_BACKEND` does not break existing blobs.

## Project layout

```
app/controllers/application_controller.rb   bearer-token auth
app/controllers/v1/blobs_controller.rb      HTTP layer: JSON, Base64, error -> status mapping
app/services/blob_service.rb                metadata + storage, transactional
app/services/api_token.rb                   token lookup and constant-time check
app/services/storage.rb                     backend registry / factory, error classes
app/services/storage/adapter.rb             the interface
app/services/storage/{s3,database,local,ftp}_adapter.rb
app/services/storage/s3/signer.rb           AWS Signature V4
app/models/blob.rb                          metadata (blobs table)
app/models/blob_data.rb                     database backend storage (blob_data table)
app/models/blob_storage_record.rb           connects blob_data to DB_STORAGE_URL when set
db/blob_storage_migrate/                    migrations for the optional separate database
```
