-- Run as lab_app in ha_lab through .158:6432 only during initial lab setup.
-- Does not recreate the historical IDs; those are evidence, not seed values.
CREATE TABLE IF NOT EXISTS public.connection_test (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    message text NOT NULL,
    created_at timestamptz DEFAULT now()
);
INSERT INTO public.connection_test (message)
VALUES ('Connected through PgBouncer and HAProxy') RETURNING *;
