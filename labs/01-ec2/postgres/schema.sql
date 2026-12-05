-- Run in sesac_lab as a PostgreSQL administrator, after creating login sesac_app.
CREATE TABLE IF NOT EXISTS public.infra_messages (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    body text NOT NULL CHECK (char_length(body) BETWEEN 1 AND 140)
);

GRANT CONNECT ON DATABASE sesac_lab TO sesac_app;
GRANT USAGE ON SCHEMA public TO sesac_app;
GRANT SELECT, INSERT ON TABLE public.infra_messages TO sesac_app;
GRANT USAGE ON SEQUENCE public.infra_messages_id_seq TO sesac_app;
