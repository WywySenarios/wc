--liquibase formatted sql

--changeset wc_migrator:baseline-wc
-- Baseline for the wc database. Plain CREATE TABLE / CREATE INDEX only.
-- No GRANTs here (the grants changeset below).

CREATE TABLE sessions (
    id          TEXT PRIMARY KEY,
    status      TEXT NOT NULL CHECK (status IN ('pending', 'running', 'completed', 'failed', 'unknown')),
    created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
    finished_at TIMESTAMPTZ
);

CREATE TABLE events (
    id         BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    session_id TEXT NOT NULL REFERENCES sessions (id) ON DELETE CASCADE,
    seq        INTEGER NOT NULL,
    type       TEXT NOT NULL,
    payload    JSONB NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT events_session_seq_unique UNIQUE (session_id, seq)
);

CREATE INDEX events_session_seq_idx ON events (session_id, seq);
CREATE INDEX sessions_created_at_idx ON sessions (created_at DESC);

--rollback DROP TABLE IF EXISTS events;
--rollback DROP TABLE IF EXISTS sessions;

--changeset wc_migrator:grants-wc-1
-- Per-table DML grants for wc_app.
GRANT SELECT, INSERT, UPDATE, DELETE ON sessions, events TO wc_app;
GRANT USAGE ON SCHEMA public TO wc_app;
-- Executes now; it grants only sequences that exist at execution time. A FUTURE
-- migration adding a SERIAL column MUST add a new grants-wc-<seq> changeset
-- that repeats this grant.
GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public TO wc_app;
-- Just in case the DB has some privileges that were set before liquibase.
REVOKE ALL PRIVILEGES ON TABLE public.DATABASECHANGELOG, public.DATABASECHANGELOGLOCK FROM wc_app;
--rollback REVOKE SELECT, INSERT, UPDATE, DELETE ON sessions, events FROM wc_app;
--rollback REVOKE USAGE ON SCHEMA public FROM wc_app;
--rollback REVOKE USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public FROM wc_app;
--rollback REVOKE ALL PRIVILEGES ON TABLE public.DATABASECHANGELOG, public.DATABASECHANGELOGLOCK FROM wc_app;
