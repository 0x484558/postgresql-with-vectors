# PostgreSQL with Vectors

PostgreSQL 18 on Debian 13, with pgvector for vector types, VectorChord for approximate nearest-neighbor search, and pg_tokenizer and VectorChord-bm25 for full-text search. Images are built and tested on Linux `amd64` and `arm64`.

| Component | Version |
| --- | --- |
| PostgreSQL | 18.7 |
| pgvector | 0.8.7 |
| VectorChord | 1.1.1 |
| pg_tokenizer | 0.1.1 |
| VectorChord-bm25 | 0.3.0 |

## Use the image

```sh
docker pull ghcr.io/0x484558/postgresql-with-vectors:18.7
```

The image uses the official PostgreSQL entrypoint and data layout. Mount persistent storage at `/var/lib/postgresql`. Set `POSTGRES_PASSWORD_FILE` to a mounted password file for initial setup. See the [PostgreSQL image documentation](https://hub.docker.com/_/postgres) for initialization and upgrade procedures.

The default server command preloads `vchord`, `vchord_bm25` and `pg_tokenizer`. If you supply a custom server command or configuration, keep these libraries in `shared_preload_libraries`. Connect as a database administrator and enable the extensions in each database that needs them.

```sql
CREATE EXTENSION vector;
CREATE EXTENSION vchord;
CREATE EXTENSION pg_tokenizer;
CREATE EXTENSION vchord_bm25;
```

Use a regular application role for queries and indexes. Include `bm25_catalog` in that role's database search path because the extension resolves internal types against it. [The smoke test](tests/smoke.sql) shows the schema grants and exercises both index types.

## Build and verification

```sh
docker buildx build --load --file Containerfile --tag postgres-vectors:local .
./tests/smoke.sh postgres-vectors:local 18.7
```

CI builds on a native runner for each architecture, exercises vector and BM25 indexes as a non-superuser, and scans both images with Grype. Fixable high and critical vulnerabilities fail the build. Publishing requires both builds to pass. Use the GHCR manifest digest for deployment pins.

The base image is pinned by manifest digest and the extension packages by SHA-256. The build files are [MIT-licensed](LICENSE). The image includes the [extension licenses and source revisions](licenses/README.md).
