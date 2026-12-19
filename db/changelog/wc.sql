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

--changeset wc_migrator:expand-events-1
-- Sessions becomes the conversation row.
-- Events gain typed child tables.
-- payload stays (becomes nullable) until f-events-1 so the backfill and a rolling writer switch can read it.
ALTER TABLE sessions DROP CONSTRAINT sessions_status_check;

ALTER TABLE sessions
    ADD COLUMN model             TEXT CHECK (model IS NULL OR model <> ''),
    ADD COLUMN inactive_since    TIMESTAMPTZ,
    ADD COLUMN inactivity_reason TEXT;

UPDATE sessions SET status = 'active'
 WHERE status = 'running';

UPDATE sessions
   SET status = 'idle',
       inactive_since = GREATEST(COALESCE(finished_at, created_at), created_at),
       inactivity_reason = 'answer'
 WHERE status = 'completed';

UPDATE sessions
   SET status = 'failure',
       inactive_since = GREATEST(COALESCE(finished_at, created_at), created_at),
       inactivity_reason = 'failed'
 WHERE status IN ('failed', 'unknown');

ALTER TABLE sessions
    ADD CONSTRAINT sessions_status_check CHECK (status IN (
        'pending', 'active', 'idle', 'failure')), 
    ADD CONSTRAINT sessions_inactivity_parity CHECK (
        (status IN ('pending', 'active')
            AND inactive_since IS NULL AND inactivity_reason IS NULL)
     OR (status = 'idle'
            AND inactive_since IS NOT NULL AND inactivity_reason = 'answer')
     OR (status = 'failure'
            AND inactive_since IS NOT NULL
            AND inactivity_reason IN ('failed', 'max_turns', 'interrupted'))
    ),
    ADD CONSTRAINT sessions_inactive_after_created
        CHECK (inactive_since IS NULL OR inactive_since >= created_at),
    ADD CONSTRAINT sessions_id_check
        CHECK (id ~ '^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$');

ALTER TABLE events ALTER COLUMN payload DROP NOT NULL;
-- Composite FK target so a child can pin itself to an event of the same type.
ALTER TABLE events ADD CONSTRAINT events_id_type_unique UNIQUE (id, type);

CREATE TABLE event_text (
    event_id   BIGINT PRIMARY KEY,
    event_type TEXT NOT NULL CHECK (event_type IN (
                   'assistant_delta', 'assistant_message')),
    body       TEXT NOT NULL CHECK (body <> ''),
    CONSTRAINT event_text_event_fk FOREIGN KEY (event_id, event_type)
        REFERENCES events (id, type) ON DELETE CASCADE
);

CREATE TABLE event_tool_call (
    event_id   BIGINT PRIMARY KEY,
    event_type TEXT NOT NULL DEFAULT 'tool_call' CHECK (event_type = 'tool_call'),
    call_id    TEXT NOT NULL CHECK (call_id <> ''),
    name       TEXT NOT NULL CHECK (name <> ''),
    arguments  TEXT NOT NULL DEFAULT '',
    CONSTRAINT event_tool_call_event_fk FOREIGN KEY (event_id, event_type)
        REFERENCES events (id, type) ON DELETE CASCADE,
    CONSTRAINT event_tool_call_id_name_unique UNIQUE (event_id, name)
);

CREATE TABLE event_tool_result (
    event_id      BIGINT PRIMARY KEY,
    event_type    TEXT NOT NULL DEFAULT 'tool_result' CHECK (event_type = 'tool_result'),
    call_event_id BIGINT NOT NULL,
    started_at    TIMESTAMPTZ NOT NULL,
    exit_code     INTEGER NOT NULL,
    duration_ms   BIGINT NOT NULL CHECK (duration_ms >= 0),
    output        TEXT NOT NULL,
    truncated     BOOLEAN NOT NULL,
    CONSTRAINT event_tool_result_event_fk FOREIGN KEY (event_id, event_type)
        REFERENCES events (id, type) ON DELETE CASCADE,
    CONSTRAINT event_tool_result_call_fk FOREIGN KEY (call_event_id)
        REFERENCES event_tool_call (event_id) ON DELETE CASCADE,
    CONSTRAINT event_tool_result_one_per_call UNIQUE (call_event_id)
);

CREATE TABLE event_error (
    event_id   BIGINT PRIMARY KEY,
    event_type TEXT NOT NULL DEFAULT 'error' CHECK (event_type = 'error'),
    message    TEXT NOT NULL CHECK (message <> ''),
    CONSTRAINT event_error_event_fk FOREIGN KEY (event_id, event_type)
        REFERENCES events (id, type) ON DELETE CASCADE
);

CREATE TABLE event_turn_end (
    event_id   BIGINT PRIMARY KEY,
    event_type TEXT NOT NULL DEFAULT 'turn_end' CHECK (event_type = 'turn_end'),
    reason     TEXT NOT NULL CHECK (reason IN (
                   'answer', 'failed', 'max_turns', 'interrupted')),
    CONSTRAINT event_turn_end_event_fk FOREIGN KEY (event_id, event_type)
        REFERENCES events (id, type) ON DELETE CASCADE
);

CREATE VIEW event_feed AS
SELECT e.session_id, e.seq, e.type, e.created_at,
       t.body        AS text,
       c.call_id     AS tool_call_id,
       c.name        AS tool_name,
       c.arguments   AS tool_arguments,
       rc.call_id    AS result_call_id,
       rc.name       AS result_name,
       r.started_at, r.exit_code, r.duration_ms, r.output, r.truncated,
       er.message,
       te.reason     AS turn_end_reason,
       COALESCE(te.reason = 'answer', false) AS ok
FROM events e
LEFT JOIN event_text        t  ON t.event_id  = e.id
LEFT JOIN event_tool_call   c  ON c.event_id  = e.id
LEFT JOIN event_tool_result r  ON r.event_id  = e.id
LEFT JOIN event_tool_call   rc ON rc.event_id = r.call_event_id
LEFT JOIN event_error       er ON er.event_id = e.id
LEFT JOIN event_turn_end    te ON te.event_id = e.id;

--changeset wc_migrator:backfill-events-payloads
-- Move the old payload shapes into the child tables.
-- Tighten events.type.
-- Migrates data from the payload column into the respective child tables.

UPDATE sessions s
   SET model = start.model
  FROM (
        SELECT DISTINCT ON (session_id) session_id, payload->>'model' AS model
          FROM events
         WHERE type = 'session_start' AND COALESCE(payload->>'model', '') <> ''
         ORDER BY session_id, id
       ) AS start
 WHERE s.id = start.session_id;

-- session_end becomes turn_end before the child FK is inserted.
UPDATE events SET type = 'turn_end' WHERE type = 'session_end';

INSERT INTO event_turn_end (event_id, event_type, reason)
SELECT id, 'turn_end',
       CASE WHEN COALESCE((payload->>'ok')::boolean, false)
            THEN 'answer' ELSE 'failed' END
  FROM events
 WHERE type = 'turn_end';

INSERT INTO event_text (event_id, event_type, body)
SELECT id, type, payload->>'text'
  FROM events
 WHERE type IN ('assistant_delta', 'assistant_message')
   AND COALESCE(payload->>'text', '') <> '';

INSERT INTO event_tool_call (event_id, event_type, call_id, name, arguments)
SELECT id, 'tool_call', payload->>'id', payload->>'name',
       COALESCE(payload->>'args', '')
  FROM events
 WHERE type = 'tool_call';

INSERT INTO event_tool_result (
    event_id, event_type, call_event_id, started_at,
    exit_code, duration_ms, output, truncated)
SELECT r.id, 'tool_result', c.id,
       r.created_at - (COALESCE((r.payload->>'duration_ms')::bigint, 0)
                       * interval '1 millisecond'),
       COALESCE((r.payload->>'exit')::int, -1),
       COALESCE((r.payload->>'duration_ms')::bigint, 0),
       COALESCE(r.payload->>'output', ''),
       COALESCE((r.payload->>'truncated')::boolean, false)
  FROM events r
  JOIN LATERAL (
        SELECT c.id
          FROM events c
         WHERE c.session_id = r.session_id
           AND c.type = 'tool_call'
           AND c.payload->>'id' = r.payload->>'id'
           AND c.seq < r.seq
         ORDER BY c.seq DESC
         LIMIT 1
       ) c ON true
 WHERE r.type = 'tool_result';

INSERT INTO event_error (event_id, event_type, message)
SELECT id, 'error', payload->>'message'
  FROM events
 WHERE type = 'error' AND COALESCE(payload->>'message', '') <> '';

-- session_start is no longer an event; the model now lives on sessions.
DELETE FROM events WHERE type = 'session_start';

ALTER TABLE events
    ADD CONSTRAINT events_type_check CHECK (type IN (
        'assistant_delta', 'assistant_message',
        'tool_call', 'tool_result', 'error', 'turn_end'));

--changeset wc_migrator:grants-events
-- DML for the typed child tables and read access to the replay view.
GRANT SELECT, INSERT, UPDATE, DELETE ON
    event_text, event_tool_call, event_tool_result, event_error, event_turn_end
    TO wc_app;
GRANT SELECT ON event_feed TO wc_app;
GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public TO wc_app;
--rollback REVOKE SELECT, INSERT, UPDATE, DELETE ON event_text, event_tool_call, event_tool_result, event_error, event_turn_end FROM wc_app;
--rollback REVOKE SELECT ON event_feed FROM wc_app;

--changeset wc_migrator:drop-events-payload-destructive
ALTER TABLE events DROP COLUMN payload;
ALTER TABLE sessions DROP COLUMN finished_at;

--changeset wc_migrator:harness-claims-1
-- Claim/lease columns for the long-lived harness worker. A lease expiry is an
-- interruption and reuses 'interrupted'; sessions_inactivity_parity and
-- event_turn_end.reason are unchanged.
ALTER TABLE sessions
    ADD COLUMN worker_id        TEXT,
    ADD COLUMN lease_expires_at TIMESTAMPTZ,
    ADD COLUMN attempts         INTEGER NOT NULL DEFAULT 0;

ALTER TABLE sessions
    ADD CONSTRAINT sessions_lease_parity CHECK (
        (status = 'active' AND worker_id IS NOT NULL AND lease_expires_at IS NOT NULL)
     OR (status <> 'active' AND worker_id IS NULL AND lease_expires_at IS NULL)),
    ADD CONSTRAINT sessions_worker_id_check CHECK (
        worker_id IS NULL OR worker_id ~ '^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$');

CREATE INDEX sessions_pending_idx ON sessions (created_at) WHERE status = 'pending';

-- Single-quoted body (not dollar-quoted) so Liquibase's splitter stays correct.
CREATE FUNCTION wc_notify_pending() RETURNS trigger
LANGUAGE plpgsql
AS 'BEGIN PERFORM pg_notify(''wc_wake'', ''''); RETURN NULL; END';

CREATE TRIGGER sessions_notify_insert
    AFTER INSERT ON sessions
    FOR EACH ROW WHEN (NEW.status = 'pending')
    EXECUTE FUNCTION wc_notify_pending();

CREATE TRIGGER sessions_notify_requeue
    AFTER UPDATE OF status ON sessions
    FOR EACH ROW WHEN (NEW.status = 'pending' AND OLD.status IS DISTINCT FROM 'pending')
    EXECUTE FUNCTION wc_notify_pending();
--rollback DROP TRIGGER IF EXISTS sessions_notify_requeue ON sessions;
--rollback DROP TRIGGER IF EXISTS sessions_notify_insert ON sessions;
--rollback DROP FUNCTION IF EXISTS wc_notify_pending();
--rollback DROP INDEX IF EXISTS sessions_pending_idx;
--rollback ALTER TABLE sessions DROP CONSTRAINT IF EXISTS sessions_worker_id_check;
--rollback ALTER TABLE sessions DROP CONSTRAINT IF EXISTS sessions_lease_parity;
--rollback ALTER TABLE sessions DROP COLUMN IF EXISTS attempts;
--rollback ALTER TABLE sessions DROP COLUMN IF EXISTS lease_expires_at;
--rollback ALTER TABLE sessions DROP COLUMN IF EXISTS worker_id;

--changeset wc_migrator:chat-messages-1
ALTER TABLE events DROP CONSTRAINT events_type_check;
ALTER TABLE event_text DROP CONSTRAINT event_text_event_type_check;

ALTER TABLE events
    ADD CONSTRAINT events_type_check CHECK (type IN (
        'user_message', 'assistant_delta', 'assistant_message',
        'tool_call', 'tool_result', 'error', 'turn_end'));

ALTER TABLE event_text
    ADD CONSTRAINT event_text_event_type_check CHECK (event_type IN (
        'user_message', 'assistant_delta', 'assistant_message'));

--rollback ALTER TABLE event_text DROP CONSTRAINT event_text_event_type_check;
--rollback ALTER TABLE events DROP CONSTRAINT events_type_check;
--rollback ALTER TABLE event_text ADD CONSTRAINT event_text_event_type_check CHECK (event_type IN ('assistant_delta', 'assistant_message'));
--rollback ALTER TABLE events ADD CONSTRAINT events_type_check CHECK (type IN ('assistant_delta', 'assistant_message', 'tool_call', 'tool_result', 'error', 'turn_end'));

--changeset wc_migrator:sessions-agent-1
-- Each session pins the agent chosen at creation.
-- Existing rows and inserts that omit the column default to scribe.
ALTER TABLE sessions
    ADD COLUMN agent TEXT NOT NULL DEFAULT 'scribe'
        CONSTRAINT sessions_agent_check CHECK (agent ~ '^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$');
--rollback ALTER TABLE sessions DROP COLUMN IF EXISTS agent;

--changeset wc_migrator:event-turn-end-agent-1
-- Add the agent to the turn-end event.
ALTER TABLE event_turn_end
    ADD COLUMN agent TEXT
        CONSTRAINT event_turn_end_agent_check
        CHECK (agent IS NULL OR agent ~ '^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$');

UPDATE event_turn_end te
   SET agent = s.agent
  FROM events e
  JOIN sessions s ON s.id = e.session_id
 WHERE te.event_id = e.id;
--rollback ALTER TABLE event_turn_end DROP COLUMN IF EXISTS agent;

--changeset wc_migrator:mcp-status-1
-- Per-session MCP discovery outcome. The harness upserts one row per server
-- per turn; the dashboard reads the latest row per server.
CREATE TABLE session_mcp (
    session_id  TEXT NOT NULL REFERENCES sessions (id) ON DELETE CASCADE,
    server      TEXT NOT NULL,
    url         TEXT NOT NULL,
    transport   TEXT NOT NULL,
    status      TEXT NOT NULL CHECK (status IN ('connected', 'failed')),
    tool_count  INTEGER NOT NULL DEFAULT 0 CHECK (tool_count >= 0),
    tools       JSONB NOT NULL DEFAULT '[]',
    error       TEXT NOT NULL DEFAULT '',
    duration_ms BIGINT NOT NULL DEFAULT 0 CHECK (duration_ms >= 0),
    updated_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (session_id, server)
);

CREATE INDEX session_mcp_server_updated_idx ON session_mcp (server, updated_at DESC);
GRANT SELECT, INSERT, UPDATE, DELETE ON session_mcp TO wc_app;
--rollback DROP TABLE IF EXISTS session_mcp;

--changeset wc_migrator:session-name-1
-- Optional user-facing conversation name.
-- name_dirty marks a name set by a human.
ALTER TABLE sessions
    ADD COLUMN name TEXT
        CONSTRAINT sessions_name_check
        CHECK (name IS NULL OR (name <> '' AND char_length(name) <= 100)),
    ADD COLUMN name_dirty BOOLEAN NOT NULL DEFAULT false,
    ADD CONSTRAINT sessions_name_dirty_parity
        CHECK (NOT name_dirty OR name IS NOT NULL);
--rollback ALTER TABLE sessions DROP CONSTRAINT IF EXISTS sessions_name_dirty_parity;
--rollback ALTER TABLE sessions DROP COLUMN IF EXISTS name_dirty;
--rollback ALTER TABLE sessions DROP COLUMN IF EXISTS name;

--changeset wc_migrator:sessions-project-1
-- Each session pins the project chosen at creation. Existing rows keep the old static workspace.
ALTER TABLE sessions ADD COLUMN project TEXT;

UPDATE sessions SET project = 'fuse-test-project' WHERE project IS NULL;

ALTER TABLE sessions
    ALTER COLUMN project SET NOT NULL,
    ADD CONSTRAINT sessions_project_check
        CHECK (project ~ '^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$');
--rollback ALTER TABLE sessions DROP COLUMN IF EXISTS project;

--changeset wc_migrator:sessions-subagent-1
-- Manual conversations have source = 'manual'.
-- A subagent invocation is a child session pinned to its parent session and the parent's task tool_call event.
ALTER TABLE sessions
    ADD COLUMN source TEXT NOT NULL DEFAULT 'manual',
    ADD COLUMN parent_session_id TEXT,
    ADD COLUMN parent_tool_call_id BIGINT;

ALTER TABLE sessions
    ADD CONSTRAINT sessions_source_check CHECK (source IN ('manual', 'subagent')),
    ADD CONSTRAINT sessions_parent_parity CHECK (
        (source = 'subagent'
            AND parent_session_id IS NOT NULL AND parent_tool_call_id IS NOT NULL)
     OR (source = 'manual'
            AND parent_session_id IS NULL AND parent_tool_call_id IS NULL)
    ),
    ADD CONSTRAINT sessions_parent_not_self
        CHECK (parent_session_id IS NULL OR parent_session_id <> id),
    ADD CONSTRAINT sessions_parent_session_fk
        FOREIGN KEY (parent_session_id) REFERENCES sessions (id) ON DELETE CASCADE,
    ADD CONSTRAINT sessions_parent_tool_call_fk
        FOREIGN KEY (parent_tool_call_id) REFERENCES event_tool_call (event_id) ON DELETE CASCADE;

CREATE INDEX sessions_parent_session_idx ON sessions (parent_session_id);
CREATE INDEX sessions_source_created_idx ON sessions (source, created_at DESC);
--rollback DROP INDEX IF EXISTS sessions_source_created_idx;
--rollback DROP INDEX IF EXISTS sessions_parent_session_idx;
--rollback ALTER TABLE sessions DROP CONSTRAINT IF EXISTS sessions_parent_tool_call_fk;
--rollback ALTER TABLE sessions DROP CONSTRAINT IF EXISTS sessions_parent_session_fk;
--rollback ALTER TABLE sessions DROP CONSTRAINT IF EXISTS sessions_parent_not_self;
--rollback ALTER TABLE sessions DROP CONSTRAINT IF EXISTS sessions_parent_parity;
--rollback ALTER TABLE sessions DROP CONSTRAINT IF EXISTS sessions_source_check;
--rollback ALTER TABLE sessions DROP COLUMN IF EXISTS parent_tool_call_id;
--rollback ALTER TABLE sessions DROP COLUMN IF EXISTS parent_session_id;
--rollback ALTER TABLE sessions DROP COLUMN IF EXISTS source;

--changeset wc_migrator:sessions-notify-done-1
-- Notify waiters when an active session finishes (idle or failure), including ReapExpired failing an expired session.
-- The payload is the session id.
CREATE FUNCTION wc_notify_done() RETURNS trigger
LANGUAGE plpgsql
AS 'BEGIN PERFORM pg_notify(''wc_session_done'', NEW.id); RETURN NULL; END';

CREATE TRIGGER sessions_notify_done
    AFTER UPDATE OF status ON sessions
    FOR EACH ROW WHEN (NEW.status IN ('idle', 'failure') AND OLD.status = 'active')
    EXECUTE FUNCTION wc_notify_done();
--rollback DROP TRIGGER IF EXISTS sessions_notify_done ON sessions;
--rollback DROP FUNCTION IF EXISTS wc_notify_done();

--changeset wc_migrator:plans-1
-- Session-owned structured plans.
-- data is the validated plan JSON.
-- Rendered Markdown is derived after read.
CREATE TABLE plans (
    id          BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    session_id  TEXT NOT NULL REFERENCES sessions (id) ON DELETE CASCADE,
    type        TEXT NOT NULL
        CONSTRAINT plans_type_check
        CHECK (type IN ('quick', 'tdd', 'migration', 'policy', 'config')),
    name        TEXT NOT NULL
        CONSTRAINT plans_name_check
        CHECK (name ~ '^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$'),
    title       TEXT NOT NULL
        CONSTRAINT plans_title_check
        CHECK (btrim(title) <> '' AND char_length(title) <= 100),
    description TEXT NOT NULL
        CONSTRAINT plans_description_check
        CHECK (btrim(description) <> ''),
    data        JSONB NOT NULL
        CONSTRAINT plans_data_object_check
        CHECK (jsonb_typeof(data) = 'object'),
    revision    BIGINT NOT NULL DEFAULT 1
        CONSTRAINT plans_revision_check
        CHECK (revision > 0),
    created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT plans_session_name_unique UNIQUE (session_id, name),
    CONSTRAINT plans_data_size_check CHECK (octet_length(data::text) <= 65536)
);

CREATE INDEX plans_session_updated_idx ON plans (session_id, updated_at DESC);
--rollback DROP TABLE IF EXISTS plans;

--changeset wc_migrator:grants-plans-1
-- DML for plans. The identity sequence is created after grants-wc-1.
GRANT SELECT, INSERT, UPDATE, DELETE ON plans TO wc_app;
GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public TO wc_app;
--rollback REVOKE SELECT, INSERT, UPDATE, DELETE ON plans FROM wc_app;
--rollback REVOKE USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public FROM wc_app;

--changeset wc_migrator:sessions-reasoning-effort-1
-- Optional per-session reasoning effort; wc-web validates it against live model metadata before persistence.
-- NULL keeps the upstream default.
ALTER TABLE sessions
    ADD COLUMN reasoning_effort TEXT
        CONSTRAINT sessions_reasoning_effort_check CHECK (
            reasoning_effort IS NULL OR (
                reasoning_effort <> ''
                AND char_length(reasoning_effort) <= 32
                AND btrim(reasoning_effort) = reasoning_effort
            )
        );
--rollback ALTER TABLE sessions DROP COLUMN IF EXISTS reasoning_effort;

--changeset wc_migrator:event-usage-1
-- Per-model-call token usage, one row per usage event.
-- prompt_tokens is the context size of that call.
-- The UI sums prompt + completion for totals.
ALTER TABLE events DROP CONSTRAINT events_type_check;

ALTER TABLE events
    ADD CONSTRAINT events_type_check CHECK (type IN (
        'user_message', 'assistant_delta', 'assistant_message',
        'tool_call', 'tool_result', 'error', 'turn_end', 'usage'));

CREATE TABLE event_usage (
    event_id          BIGINT PRIMARY KEY,
    event_type        TEXT NOT NULL DEFAULT 'usage' CHECK (event_type = 'usage'),
    model             TEXT CHECK (model IS NULL OR model <> ''),
    prompt_tokens     INTEGER NOT NULL CHECK (prompt_tokens >= 0),
    completion_tokens INTEGER NOT NULL CHECK (completion_tokens >= 0),
    cached_tokens     INTEGER CHECK (cached_tokens IS NULL OR cached_tokens >= 0),
    reasoning_tokens  INTEGER CHECK (reasoning_tokens IS NULL OR reasoning_tokens >= 0),
    CONSTRAINT event_usage_event_fk FOREIGN KEY (event_id, event_type)
        REFERENCES events (id, type) ON DELETE CASCADE
);

CREATE OR REPLACE VIEW event_feed AS
SELECT e.session_id, e.seq, e.type, e.created_at,
       t.body        AS text,
       c.call_id     AS tool_call_id,
       c.name        AS tool_name,
       c.arguments   AS tool_arguments,
       rc.call_id    AS result_call_id,
       rc.name       AS result_name,
       r.started_at, r.exit_code, r.duration_ms, r.output, r.truncated,
       er.message,
       te.reason     AS turn_end_reason,
       COALESCE(te.reason = 'answer', false) AS ok,
       u.model       AS usage_model,
       u.prompt_tokens,
       u.completion_tokens,
       u.cached_tokens,
       u.reasoning_tokens
FROM events e
LEFT JOIN event_text        t  ON t.event_id  = e.id
LEFT JOIN event_tool_call   c  ON c.event_id  = e.id
LEFT JOIN event_tool_result r  ON r.event_id  = e.id
LEFT JOIN event_tool_call   rc ON rc.event_id = r.call_event_id
LEFT JOIN event_error       er ON er.event_id = e.id
LEFT JOIN event_turn_end    te ON te.event_id = e.id
LEFT JOIN event_usage       u  ON u.event_id  = e.id;
--rollback DROP VIEW IF EXISTS event_feed;
--rollback CREATE VIEW event_feed AS SELECT e.session_id, e.seq, e.type, e.created_at, t.body AS text, c.call_id AS tool_call_id, c.name AS tool_name, c.arguments AS tool_arguments, rc.call_id AS result_call_id, rc.name AS result_name, r.started_at, r.exit_code, r.duration_ms, r.output, r.truncated, er.message, te.reason AS turn_end_reason, COALESCE(te.reason = 'answer', false) AS ok FROM events e LEFT JOIN event_text t ON t.event_id = e.id LEFT JOIN event_tool_call c ON c.event_id = e.id LEFT JOIN event_tool_result r ON r.event_id = e.id LEFT JOIN event_tool_call rc ON rc.event_id = r.call_event_id LEFT JOIN event_error er ON er.event_id = e.id LEFT JOIN event_turn_end te ON te.event_id = e.id;
--rollback DROP TABLE IF EXISTS event_usage;
--rollback ALTER TABLE events DROP CONSTRAINT IF EXISTS events_type_check;
--rollback ALTER TABLE events ADD CONSTRAINT events_type_check CHECK (type IN ('user_message', 'assistant_delta', 'assistant_message', 'tool_call', 'tool_result', 'error', 'turn_end'));

--changeset wc_migrator:grants-event-usage-1
GRANT SELECT, INSERT, UPDATE, DELETE ON event_usage TO wc_app;
--rollback REVOKE SELECT, INSERT, UPDATE, DELETE ON event_usage FROM wc_app;
