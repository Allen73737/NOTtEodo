-- Migration: crash reports for the admin
--
-- The app files a report when it crashes (automatically) or when someone describes a
-- problem from the crash screen. Reports go through public.report_crash(), which:
--   * works signed in or signed out (anon key), so a crash before sign-in still arrives;
--   * folds repeats of the same crash (same signature, not yet fixed, last 7 days) into
--     one row with an occurrence count, so a crash loop cannot flood the table;
--   * caps sizes and how often one account or device can file.
-- Only admins (public.app_admins) read, update or delete reports. The table is in the
-- realtime publication so an admin's open app is told about a new crash at once.

CREATE TABLE IF NOT EXISTS public.crash_reports (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    last_seen_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    occurrences INTEGER NOT NULL DEFAULT 1,
    user_count INTEGER NOT NULL DEFAULT 1,
    user_id UUID REFERENCES auth.users(id) ON DELETE SET NULL,
    install_id TEXT,
    kind TEXT NOT NULL DEFAULT 'crash' CHECK (kind IN ('crash', 'user_report')),
    signature TEXT NOT NULL,
    error_type TEXT,
    message TEXT,
    stack TEXT,
    source TEXT,
    screen TEXT,
    app_version TEXT,
    platform TEXT,
    device_info TEXT,
    user_note TEXT,
    user_email TEXT,
    status TEXT NOT NULL DEFAULT 'new' CHECK (status IN ('new', 'investigating', 'fixed', 'ignored')),
    admin_notes TEXT,
    notified_at TIMESTAMPTZ,
    CONSTRAINT crash_reports_sizes CHECK (
        char_length(signature) <= 200
        AND (error_type IS NULL OR char_length(error_type) <= 200)
        AND (message IS NULL OR char_length(message) <= 2000)
        AND (stack IS NULL OR char_length(stack) <= 8000)
        AND (source IS NULL OR char_length(source) <= 80)
        AND (screen IS NULL OR char_length(screen) <= 200)
        AND (app_version IS NULL OR char_length(app_version) <= 40)
        AND (platform IS NULL OR char_length(platform) <= 80)
        AND (device_info IS NULL OR char_length(device_info) <= 300)
        AND (user_note IS NULL OR char_length(user_note) <= 2000)
        AND (user_email IS NULL OR char_length(user_email) <= 320)
        AND (admin_notes IS NULL OR char_length(admin_notes) <= 5000)
        AND (install_id IS NULL OR char_length(install_id) <= 80)
    )
);

CREATE INDEX IF NOT EXISTS crash_reports_recent_idx ON public.crash_reports (last_seen_at DESC);
CREATE INDEX IF NOT EXISTS crash_reports_signature_idx ON public.crash_reports (signature, status, last_seen_at DESC);

ALTER TABLE public.crash_reports ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.crash_reports FORCE ROW LEVEL SECURITY;
REVOKE ALL ON public.crash_reports FROM anon, authenticated;
GRANT SELECT, UPDATE, DELETE ON public.crash_reports TO authenticated;

-- Filing goes only through report_crash(); reading and triage are for admins.
CREATE POLICY "crash_select_admin" ON public.crash_reports
    FOR SELECT TO authenticated USING ((SELECT public.is_app_admin()));
CREATE POLICY "crash_update_admin" ON public.crash_reports
    FOR UPDATE TO authenticated
    USING ((SELECT public.is_app_admin()))
    WITH CHECK ((SELECT public.is_app_admin()));
CREATE POLICY "crash_delete_admin" ON public.crash_reports
    FOR DELETE TO authenticated USING ((SELECT public.is_app_admin()));

-- Who has already been counted against a report (for user_count).
CREATE TABLE IF NOT EXISTS public.crash_report_reporters (
    report_id UUID NOT NULL REFERENCES public.crash_reports(id) ON DELETE CASCADE,
    reporter TEXT NOT NULL,
    PRIMARY KEY (report_id, reporter)
);
ALTER TABLE public.crash_report_reporters ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.crash_report_reporters FORCE ROW LEVEL SECURITY;
REVOKE ALL ON public.crash_report_reporters FROM anon, authenticated;

-- Files a report. Returns the report's id and whether it is a new kind of crash
-- (the app then asks the notify-crash function to alert the admin).
CREATE OR REPLACE FUNCTION public.report_crash(
    p_kind TEXT,
    p_signature TEXT,
    p_error_type TEXT DEFAULT NULL,
    p_message TEXT DEFAULT NULL,
    p_stack TEXT DEFAULT NULL,
    p_source TEXT DEFAULT NULL,
    p_screen TEXT DEFAULT NULL,
    p_app_version TEXT DEFAULT NULL,
    p_platform TEXT DEFAULT NULL,
    p_device_info TEXT DEFAULT NULL,
    p_user_note TEXT DEFAULT NULL,
    p_user_email TEXT DEFAULT NULL,
    p_install_id TEXT DEFAULT NULL
)
RETURNS TABLE (report_id UUID, is_new BOOLEAN)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_reporter TEXT := COALESCE(v_uid::TEXT, 'install:' || left(COALESCE(p_install_id, 'unknown'), 80));
    v_kind TEXT := CASE WHEN p_kind = 'user_report' THEN 'user_report' ELSE 'crash' END;
    v_sig TEXT := left(COALESCE(NULLIF(p_signature, ''), 'unknown'), 200);
    v_existing UUID;
    v_recent INTEGER;
BEGIN
    -- At most 60 reports an hour from one account or install.
    SELECT COUNT(*) INTO v_recent FROM public.crash_report_reporters r
      JOIN public.crash_reports c ON c.id = r.report_id
     WHERE r.reporter = v_reporter AND c.last_seen_at > NOW() - INTERVAL '1 hour';
    IF v_recent >= 60 THEN
        RAISE EXCEPTION 'Too many reports. Please try again later.' USING ERRCODE = 'check_violation';
    END IF;

    -- A user's own description always gets its own row; automatic crashes fold together.
    IF v_kind = 'crash' THEN
        SELECT id INTO v_existing FROM public.crash_reports
         WHERE signature = v_sig AND kind = 'crash'
           AND status IN ('new', 'investigating')
           AND last_seen_at > NOW() - INTERVAL '7 days'
         ORDER BY last_seen_at DESC
         LIMIT 1;
    END IF;

    IF v_existing IS NOT NULL THEN
        UPDATE public.crash_reports
           SET occurrences = occurrences + 1,
               last_seen_at = NOW(),
               app_version = COALESCE(left(p_app_version, 40), app_version)
         WHERE id = v_existing;
        INSERT INTO public.crash_report_reporters (report_id, reporter)
        VALUES (v_existing, v_reporter)
        ON CONFLICT DO NOTHING;
        IF FOUND THEN
            UPDATE public.crash_reports SET user_count = user_count + 1 WHERE id = v_existing;
        END IF;
        RETURN QUERY SELECT v_existing, FALSE;
        RETURN;
    END IF;

    INSERT INTO public.crash_reports (
        user_id, install_id, kind, signature, error_type, message, stack, source, screen,
        app_version, platform, device_info, user_note, user_email
    ) VALUES (
        v_uid, left(p_install_id, 80), v_kind, v_sig, left(p_error_type, 200), left(p_message, 2000),
        left(p_stack, 8000), left(p_source, 80), left(p_screen, 200), left(p_app_version, 40),
        left(p_platform, 80), left(p_device_info, 300), left(p_user_note, 2000), left(p_user_email, 320)
    )
    RETURNING id INTO v_existing;
    INSERT INTO public.crash_report_reporters (report_id, reporter) VALUES (v_existing, v_reporter);
    RETURN QUERY SELECT v_existing, TRUE;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.report_crash(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.report_crash(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT) TO anon, authenticated, service_role;

-- Live alerts for an admin's open app (realtime honours the admin-only SELECT policy).
DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_publication WHERE pubname = 'supabase_realtime')
       AND NOT EXISTS (
           SELECT 1 FROM pg_publication_tables
            WHERE pubname = 'supabase_realtime' AND schemaname = 'public' AND tablename = 'crash_reports'
       ) THEN
        ALTER PUBLICATION supabase_realtime ADD TABLE public.crash_reports;
    END IF;
END;
$$;
