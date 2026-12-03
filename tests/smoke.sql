CREATE TEMP TABLE smoke_expected_version (version text);
INSERT INTO smoke_expected_version VALUES (:'expected_version');

DO $$
DECLARE
    actual text := split_part(current_setting('server_version'), ' ', 1);
    expected text := (SELECT version FROM smoke_expected_version);
BEGIN
    IF actual IS DISTINCT FROM expected THEN
        RAISE EXCEPTION 'expected PostgreSQL %, found %', expected, actual;
    END IF;
    IF EXISTS (
        SELECT FROM pg_extension
        WHERE extname IN ('vector', 'vchord', 'pg_tokenizer', 'vchord_bm25')
    ) THEN
        RAISE EXCEPTION 'an extension was created automatically in the default database';
    END IF;
END
$$;

CREATE ROLE smoke_app LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS;
CREATE DATABASE smoke;
REVOKE ALL ON DATABASE smoke FROM PUBLIC;
GRANT CONNECT ON DATABASE smoke TO smoke_app;

\connect smoke

DO $$
BEGIN
    IF EXISTS (
        SELECT FROM pg_extension
        WHERE extname IN ('vector', 'vchord', 'pg_tokenizer', 'vchord_bm25')
    ) THEN
        RAISE EXCEPTION 'an extension was created automatically in the new database';
    END IF;
END
$$;

CREATE EXTENSION vector;
CREATE EXTENSION vchord;
CREATE EXTENSION pg_tokenizer;
CREATE EXTENSION vchord_bm25;

DO $$
DECLARE
    mismatch record;
BEGIN
    SELECT expected.name, expected.version, installed.extversion AS actual
      INTO mismatch
      FROM (VALUES
          ('vector', '0.8.7'),
          ('vchord', '1.1.1'),
          ('pg_tokenizer', '0.1.1'),
          ('vchord_bm25', '0.3.0')
      ) AS expected(name, version)
      LEFT JOIN pg_extension AS installed ON installed.extname = expected.name
     WHERE installed.extversion IS DISTINCT FROM expected.version
     LIMIT 1;
    IF FOUND THEN
        RAISE EXCEPTION 'expected % %, found %',
            mismatch.name, mismatch.version, mismatch.actual;
    END IF;
END
$$;

SET search_path = tokenizer_catalog, public;
SELECT create_tokenizer('smoke_bert', 'model = "bert_base_uncased"');

CREATE SCHEMA smoke_app AUTHORIZATION smoke_app;
GRANT USAGE ON SCHEMA tokenizer_catalog, bm25_catalog TO smoke_app;
GRANT SELECT ON ALL TABLES IN SCHEMA tokenizer_catalog TO smoke_app;

\connect smoke smoke_app
SET search_path = smoke_app, public, tokenizer_catalog, bm25_catalog;

DO $$
DECLARE
    orchid integer[] := tokenize('orchid', 'smoke_bert');
BEGIN
    IF current_user <> 'smoke_app' OR current_setting('is_superuser') <> 'off' THEN
        RAISE EXCEPTION 'expected a non-superuser application session';
    END IF;
    IF coalesce(cardinality(orchid), 0) = 0
       OR orchid::text IS DISTINCT FROM tokenize('ORCHID', 'smoke_bert')::text
       OR orchid::text IS NOT DISTINCT FROM tokenize('marble', 'smoke_bert')::text THEN
        RAISE EXCEPTION 'bundled BERT tokenizer did not produce distinct, case-folded tokens';
    END IF;
END
$$;

CREATE TABLE documents (
    id integer PRIMARY KEY,
    embedding vector(3) NOT NULL,
    tokens bm25vector NOT NULL
);
INSERT INTO documents (id, embedding, tokens)
SELECT id, coordinates::vector, tokenize(body, 'smoke_bert')::bm25vector
  FROM (VALUES
      (1, '[1,0,0]', 'ceramic bowl'),
      (2, '[0,1,0]', 'orchid flower'),
      (3, '[0,0,1]', 'marble statue'),
      (4, '[2,2,2]', 'woven blanket')
  ) AS seed(id, coordinates, body);

CREATE INDEX documents_embedding_rq ON documents USING vchordrq (embedding vector_l2_ops)
    WITH (options = $options$
        [build.internal]
        lists = [1]
    $options$);

CREATE INDEX documents_tokens_bm25 ON documents USING bm25 (tokens bm25_ops);
ANALYZE documents;
SET enable_seqscan = off;
SET vchordrq.probes = '1';

DO $$
DECLARE
    search record;
    top_id integer;
    plan jsonb;
BEGIN
    FOR search IN
        SELECT * FROM (VALUES
            ('documents_embedding_rq', 1, $query$
                SELECT id FROM documents
                ORDER BY embedding <-> '[1,0,0]'::vector LIMIT 1
            $query$),
            ('documents_tokens_bm25', 2, $query$
                SELECT id FROM documents
                ORDER BY tokens <&> to_bm25query(
                    'documents_tokens_bm25', tokenize('ORCHID', 'smoke_bert')::bm25vector
                ) LIMIT 1
            $query$)
        ) AS searches(index_name, expected_id, query)
    LOOP
        EXECUTE 'EXPLAIN (ANALYZE, FORMAT JSON) ' || search.query INTO plan;
        IF NOT jsonb_path_exists(
            plan, '$.** ? (@."Index Name" == $index && @."Actual Loops" > 0)',
            jsonb_build_object('index', search.index_name)
        ) THEN
            RAISE EXCEPTION 'query did not use %: %', search.index_name, plan;
        END IF;
        EXECUTE search.query INTO top_id;
        IF top_id IS DISTINCT FROM search.expected_id THEN
            RAISE EXCEPTION '% expected top document %, returned %',
                search.index_name, search.expected_id, top_id;
        END IF;
        RAISE NOTICE 'exercised % and verified top document %', search.index_name, top_id;
    END LOOP;
END
$$;
