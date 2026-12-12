-- Migration: in-app announcements from the admin to every user
--
-- Uses public.announcements (title, body_md, severity, target, audience, starts_at,
-- ends_at, is_active, ...). The table is created here only when it does not exist yet;
-- a database that already has it keeps its own policies untouched.
--
-- The app shows the newest live notice whose target is 'app' or 'both' as a banner,
-- and hears about changes over realtime. Publishing retires the previous app notice,
-- which stays as history that only admins can read.

DO $$
BEGIN
    IF to_regclass('public.announcements') IS NULL THEN
        CREATE TABLE public.announcements (
            id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
            title TEXT NOT NULL CHECK (char_length(title) BETWEEN 1 AND 120),
            body_md TEXT NOT NULL DEFAULT '' CHECK (char_length(body_md) <= 2000),
            severity TEXT NOT NULL DEFAULT 'info' CHECK (severity IN ('info', 'notice', 'warning', 'critical')),
            target TEXT NOT NULL DEFAULT 'both' CHECK (target IN ('web', 'app', 'both')),
            audience TEXT NOT NULL DEFAULT 'all' CHECK (audience IN ('all', 'signed_in')),
            starts_at TIMESTAMPTZ,
            ends_at TIMESTAMPTZ,
            cta_label TEXT CHECK (cta_label IS NULL OR char_length(cta_label) <= 40),
            cta_url TEXT,
            is_active BOOLEAN NOT NULL DEFAULT TRUE,
            created_by UUID DEFAULT auth.uid(),
            created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
            updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
            CHECK (ends_at IS NULL OR starts_at IS NULL OR ends_at > starts_at)
        );
        ALTER TABLE public.announcements ENABLE ROW LEVEL SECURITY;
        CREATE POLICY announcements_public_read ON public.announcements
            FOR SELECT TO anon, authenticated
            USING (is_active AND (starts_at IS NULL OR starts_at <= NOW()) AND (ends_at IS NULL OR ends_at > NOW())
                   AND (audience = 'all' OR auth.uid() IS NOT NULL));
        CREATE POLICY admin_read_all ON public.announcements FOR SELECT TO authenticated USING ((SELECT public.is_app_admin()));
        CREATE POLICY admin_insert ON public.announcements FOR INSERT TO authenticated WITH CHECK ((SELECT public.is_app_admin()));
        CREATE POLICY admin_update ON public.announcements FOR UPDATE TO authenticated
            USING ((SELECT public.is_app_admin())) WITH CHECK ((SELECT public.is_app_admin()));
        CREATE POLICY admin_delete ON public.announcements FOR DELETE TO authenticated USING ((SELECT public.is_app_admin()));
        GRANT SELECT ON public.announcements TO anon, authenticated;
        GRANT INSERT, UPDATE, DELETE ON public.announcements TO authenticated;
    END IF;
END;
$$;

-- Admin: publish one app notice (an empty message just clears the live one).
CREATE OR REPLACE FUNCTION public.publish_announcement(p_message TEXT)
RETURNS public.announcements
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = public
AS $$
DECLARE
    v_msg TEXT := btrim(coalesce(p_message, ''));
    v_row public.announcements;
BEGIN
    IF NOT public.is_app_admin() THEN
        RAISE EXCEPTION 'Only admins can publish announcements' USING ERRCODE = '42501';
    END IF;
    UPDATE public.announcements
       SET is_active = FALSE,
           ends_at = GREATEST(NOW(), coalesce(starts_at, NOW()) + INTERVAL '1 second'),
           updated_at = NOW()
     WHERE is_active AND target IN ('app', 'both');
    IF v_msg = '' THEN
        RETURN NULL;
    END IF;
    INSERT INTO public.announcements (title, body_md, target)
    VALUES (left(v_msg, 120), CASE WHEN char_length(v_msg) > 120 THEN left(v_msg, 2000) ELSE '' END, 'app')
    RETURNING * INTO v_row;
    RETURN v_row;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.publish_announcement(TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.publish_announcement(TEXT) TO authenticated;

-- Open apps get new and cleared notices live.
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
