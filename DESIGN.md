# Design

## Architecture

```
           HTTP (JSON, Base64)
                  │
   ┌──────────────▼──────────────┐
   │ ApplicationController       │  Bearer token check on every request
   │ V1::BlobsController         │  validates input, Base64 decode/encode,
   └──────────────┬──────────────┘  maps errors to status codes
                  │ raw bytes
   ┌──────────────▼──────────────┐
   │ BlobService                 │  metadata row + storage write, in one transaction
   └───────┬──────────────┬──────┘
           │              │ Storage.adapter(name)
   ┌───────▼──────┐  ┌────▼─────────────────────────────────────┐
   │ Blob (blobs) │  │ Storage::Adapter   store(id, data)        │
   │ metadata     │  │                    retrieve(id) -> bytes  │
   └──────────────┘  └───┬──────────┬───────────┬──────────┬────┘
                         │          │           │          │
                    S3Adapter  DatabaseAdapter LocalAdapter FtpAdapter
                   (Net::HTTP  (blob_data      (files under (net-ftp)
                    + SigV4)    table)          a root dir)
```

Each layer knows only the layer below it:

- **Controller**: speaks HTTP. It never sees a storage backend.
- **BlobService**: coordinates the metadata table and storage. It asks `Storage` for an adapter by name and treats every adapter the same.
- **Storage::Adapter**: the contract. Every adapter takes and returns raw bytes and raises the same errors: `Storage::NotFoundError` when nothing is stored under an id, `Storage::Error` for any other failure.
- **Storage.adapter(name)**: a small factory with a registry (`Storage::ADAPTERS`). It builds the adapter for `STORAGE_BACKEND`. Each adapter's `.from_env` reads its own settings, and its constructor takes plain keyword arguments, so tests build adapters without touching ENV.

The adapters are interchangeable, and the tests check that. `test/support/storage_adapter_contract.rb` is one set of behavioural tests that every adapter's test includes, and it also runs against the real MinIO and FTP servers in the live tests.

## Request flows

**POST /v1/blobs**

1. Authenticate (401 on failure).
2. Validate `id` (non-empty string, ≤ 1024 bytes) and strictly decode `data` (422 on failure).
3. `BlobService#create`, in a single database transaction:
   1. `INSERT` into `blobs`. The id is the primary key, so a duplicate fails here with `RecordNotUnique` → **409**, before anything has been written to storage. Even two simultaneous requests can't overwrite each other.
   2. `adapter.store(id, bytes)`. If this raises, the transaction rolls back and **no metadata row is left behind** (→ 502).
4. 201 with id, size and created_at.

With the database backend in its default mode (same database), both inserts share the transaction, so they are fully atomic. With `DB_STORAGE_URL` set, `blob_data` is in another database and behaves like an external backend. With external backends, one edge case remains: if storing succeeds but the final `COMMIT` fails, the bytes stay behind with no metadata pointing to them. They are invisible to the API, and a cleanup job could remove them.

**GET /v1/blobs/\*id**

1. Authenticate.
2. `Blob.find(id)` → 404 if missing.
3. `Storage.adapter(blob.backend).retrieve(id)`. The adapter comes from the backend recorded on the row, not the current setting, so old blobs survive a configuration change.
4. Respond with Base64 data, `size` as a string and `created_at` in UTC ISO 8601 (`2023-01-22T21:37:55Z`), as in the brief.

## Adapters

| Adapter  | Object name | Notes |
|----------|-------------|-------|
| Database | `blob_data.blob_id = id` | Separate table, binary column, no foreign key to `blobs`: it plays the role of an external store. By default it lives in the app database. If `DB_STORAGE_URL` is set, `BlobStorageRecord` uses `connects_to` to put it in that separate database (Rails multiple databases), and the adapter code doesn't change. |
| Local    | `<root>/ab/cd/SHA256(id)` | Hashing makes path traversal impossible and handles any characters. Two levels of subdirectories keep directories small. Write to a temp file, then `rename` (atomic). |
| S3       | `<endpoint>/<bucket>/SHA256(id)` | Path-style URLs for MinIO. Hashing needed: MinIO returns 400 for keys containing `..` or `//`, and keys are limited to 1024 bytes. |
| FTP      | `SHA256(id)` in the configured directory | Passive, binary. Upload to a temp name, then `RNFR`/`RNTO`. Reply code 550 → `NotFoundError`. |

## AWS Signature Version 4

S3 authenticates every request with an HMAC signature over a normalised description of the request. The secret key is never sent. `Storage::S3::Signer` implements this using only `OpenSSL::HMAC` and `OpenSSL::Digest`.

For `PUT /simple-drive/<key>` to MinIO at 2026-12-09 10:00:00 UTC:

**1. Canonical request.** One exact string that client and server can both rebuild:

```
PUT                                   ← method
/simple-drive/2cf24db...              ← URI-encoded path (S3: encoded once)
                                      ← canonical query string (sorted; empty here)
content-type:application/octet-stream ← headers: lowercase, trimmed, sorted,
host:localhost:9000                     one per line (port kept since it is not 80/443)
x-amz-content-sha256:9f86d08...
x-amz-date:20261209T100000Z
                                      ← (blank line ends the header block)
content-type;host;x-amz-content-sha256;x-amz-date   ← signed header names
9f86d08...                            ← SHA-256 of the body (hex)
```

Hashing the body into the signature means the server can tell if the payload was altered in transit.

**2. String to sign**

```
AWS4-HMAC-SHA256
20261209T100000Z
20261209/us-east-1/s3/aws4_request     ← credential scope
<hex SHA-256 of the canonical request>
```

**3. Signing key**: the secret is chained through HMACs, so the derived key works for only one day, region and service:

```
kDate    = HMAC("AWS4" + secret, "20261209")
kRegion  = HMAC(kDate,    "us-east-1")
kService = HMAC(kRegion,  "s3")
kSigning = HMAC(kService, "aws4_request")
```

**4. Signature and header**

```
signature = hex(HMAC(kSigning, string_to_sign))

Authorization: AWS4-HMAC-SHA256 Credential=<access key>/20261209/us-east-1/s3/aws4_request,
               SignedHeaders=content-type;host;x-amz-content-sha256;x-amz-date,
               Signature=<signature>
```

The server repeats steps 1–4 with its copy of the secret and compares the results. `X-Amz-Date` must be within about 15 minutes of the server's clock, which stops old requests from being replayed.

**How it is verified**

- `signer_test.rb` checks the canonical request, string to sign, signing key and final signatures against AWS's published worked examples (GET Object, PUT Object with an encoded key, GET with query strings, and the IAM signing-key example). Matching their SHA-256/HMAC outputs exactly shows each step is right byte for byte.
- The WebMock fake S3 recomputes each signature from the headers Net::HTTP actually sent, which catches a header that changes between signing and sending.
- The live tests make real signed requests to MinIO, including a check that a wrong secret is rejected.

## Security

- **Authentication**: `authenticate_or_request_with_http_token` on every request. The token comes from `API_TOKEN` or Rails credentials, never from code. Both values are hashed with SHA-256 and compared with `OpenSSL.fixed_length_secure_compare`, so the comparison takes the same time whatever the input and leaks neither content nor length. If no token is configured, every request is rejected. Rails' default `/up` route is not mounted, so no route skips authentication.
- **Untrusted ids**: an id never becomes a file path, FTP path or raw S3 key. Only its hash does.
- **Error responses**: backend errors are logged in full but returned only as `"Storage backend error"`, so internal hosts and messages are not exposed.
- **Secrets**: `.env` is git-ignored, and `.env.example` documents every setting.

## Trade-offs and limits

- **Whole blobs in memory.** The JSON + Base64 interface requires it. That's fine for a simple drive; large files would need streaming uploads (S3 multipart, chunked FTP) and a non-JSON transport.
- **Transaction held during the storage write.** This is what gives the no-orphan guarantee. With SQLite, writes are serialized anyway; on PostgreSQL only the new row is locked.
- **One token.** As the brief asks ("keep it simple"). Per-client tokens would mean a `tokens` table storing token digests.
- **No delete or list endpoints.** They're not in the brief, but the interface makes them easy to add: `delete(id)` on each adapter.
