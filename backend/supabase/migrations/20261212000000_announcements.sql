-- Migration: in-app announcements from the admin to every user
--
-- An admin publishes a short notice; every app (signed in or not) shows the newest
-- active one as a banner and hears about new ones live. Publishing a new announcement
-- or clearing the banner keeps the old ones as history, which only admins can read.

CREATE TABLE IF NOT EXISTS public.announcements (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    created_by UUID DEFAULT auth.uid() REFERENCES auth.users(id) ON DELETE SET NULL,
    message TEXT NOT NULL CHECK (char_length(btrim(message)) BETWEEN 1 AND 500),
    active BOOLEAN NOT NULL DEFAULT TRUE,
    cleared_at TIMESTAMPTZ
);

CREATE INDEX IF NOT EXISTS announcements_created_idx ON public.announcements (created_at DESC);
CREATE INDEX IF NOT EXISTS announcements_active_idx ON public.announcements (created_at DESC) WHERE active;

ALTER TABLE public.announcements ENABLE ROW LEVEL SECURITY;

-- Everyone sees the live banner; admins also see the history.
DROP POLICY IF EXISTS "announcements_select" ON public.announcements;
CREATE POLICY "announcements_select" ON public.announcements
    FOR SELECT TO anon, authenticated
    USING (active OR (SELECT public.is_app_admin()));

-- Only admins publish, clear or remove announcements.
DROP POLICY IF EXISTS "announcements_insert_admin" ON public.announcements;
CREATE POLICY "announcements_insert_admin" ON public.announcements
    FOR INSERT TO authenticated
    WITH CHECK ((SELECT public.is_app_admin()));
DROP POLICY IF EXISTS "announcements_update_admin" ON public.announcements;
CREATE POLICY "announcements_update_admin" ON public.announcements
    FOR UPDATE TO authenticated
    USING ((SELECT public.is_app_admin()))
    WITH CHECK ((SELECT public.is_app_admin()));
DROP POLICY IF EXISTS "announcements_delete_admin" ON public.announcements;
CREATE POLICY "announcements_delete_admin" ON public.announcements
    FOR DELETE TO authenticated
    USING ((SELECT public.is_app_admin()));

GRANT SELECT ON public.announcements TO anon, authenticated;
GRANT INSERT, UPDATE, DELETE ON public.announcements TO authenticated;

-- Publishing retires the previous banner, so only one is live at a time.
CREATE OR REPLACE FUNCTION public.publish_announcement(p_message TEXT)
RETURNS public.announcements
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = public
AS $$
DECLARE
    v_row public.announcements;
BEGIN
    IF NOT public.is_app_admin() THEN
        RAISE EXCEPTION 'Only admins can publish announcements' USING ERRCODE = '42501';
    END IF;
    UPDATE public.announcements SET active = FALSE, cleared_at = NOW() WHERE active;
    IF p_message IS NULL OR btrim(p_message) = '' THEN
        RETURN NULL;
    END IF;
    INSERT INTO public.announcements (message) VALUES (btrim(p_message)) RETURNING * INTO v_row;
    RETURN v_row;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.publish_announcement(TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.publish_announcement(TEXT) TO authenticated;

-- Open apps get new and cleared banners live.
DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_publication WHERE pubname = 'supabase_realtime')
       AND NOT EXISTS (
           SELECT 1 FROM pg_publication_tables
            WHERE pubname = 'supabase_realtime' AND schemaname = 'public' AND tablename = 'announcements'
       ) THEN
        ALTER PUBLICATION supabase_realtime ADD TABLE public.announcements;
    END IF;
END;
$$;
