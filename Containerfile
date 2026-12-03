ARG TARGETARCH

FROM scratch AS extensions-amd64
ADD --checksum=sha256:c0943d51cba6f7150f0be2b75adaa47f160e12404cfbab78426ddf31f7ebd0be https://apt.postgresql.org/pub/repos/apt/pool/main/p/pgvector/postgresql-18-pgvector_0.8.7-2.pgdg13%2B1_amd64.deb /pgvector.deb
ADD --checksum=sha256:7637a18a97157db8d904bb7093e5ce33b6a395c0acac9ae6b660032f3d57a33e https://github.com/supervc-stack/VectorChord/releases/download/1.1.1/postgresql-18-vchord_1.1.1-1_amd64.deb /vchord.deb
ADD --checksum=sha256:de456c9ae430efedd71691b90aa394ae1e33fdae02e61071b2ccbc1e44ed8895 https://github.com/supervc-stack/pg_tokenizer.rs/releases/download/0.1.1/postgresql-18-pg-tokenizer_0.1.1-1_amd64.deb /pg-tokenizer.deb
ADD --checksum=sha256:7b3ed7b8fc2d2d687e5e325926453051e48b0220558871c4447341ea0c984e13 https://github.com/supervc-stack/VectorChord-bm25/releases/download/0.3.0/postgresql-18-vchord-bm25_0.3.0-1_amd64.deb /vchord-bm25.deb

FROM scratch AS extensions-arm64
ADD --checksum=sha256:64ae1a4fc94ec2c2bade8f6b2be45b32b0fa76d2f41b86bc074e7dafb47e50c5 https://apt.postgresql.org/pub/repos/apt/pool/main/p/pgvector/postgresql-18-pgvector_0.8.7-2.pgdg13%2B1_arm64.deb /pgvector.deb
ADD --checksum=sha256:59dbe75a398c2df2849631de054d80e60a6c04499fa2d29eebdb04e40f28501c https://github.com/supervc-stack/VectorChord/releases/download/1.1.1/postgresql-18-vchord_1.1.1-1_arm64.deb /vchord.deb
ADD --checksum=sha256:0f1571ce205cf6d1ce25b5fba98e7681b7415b1b4285bb01ff546866323dd9ae https://github.com/supervc-stack/pg_tokenizer.rs/releases/download/0.1.1/postgresql-18-pg-tokenizer_0.1.1-1_arm64.deb /pg-tokenizer.deb
ADD --checksum=sha256:f1238bee0c445dac991778b29dd4f8afde22783b049eac3dff285acc8de4d1aa https://github.com/supervc-stack/VectorChord-bm25/releases/download/0.3.0/postgresql-18-vchord-bm25_0.3.0-1_arm64.deb /vchord-bm25.deb

FROM extensions-${TARGETARCH} AS extensions

FROM docker.io/library/postgres:18.7-trixie@sha256:64c8b0d31e4ab6ea665e8426ea406a94bf52de3c05b3a4a8bf713704eefa9328
RUN --mount=type=bind,from=extensions,target=/mnt/extensions \
    dpkg -i /mnt/extensions/*.deb

COPY licenses/ /usr/share/doc/postgresql-with-vectors/

LABEL org.opencontainers.image.title="PostgreSQL with Vectors" \
      org.opencontainers.image.description="PostgreSQL with pgvector, VectorChord, pg_tokenizer and VectorChord-bm25"

CMD ["postgres", "-c", "shared_preload_libraries=vchord,vchord_bm25,pg_tokenizer"]
