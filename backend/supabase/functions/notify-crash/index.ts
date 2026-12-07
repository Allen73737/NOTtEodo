import { serve } from "https://deno.land/std@0.168.0/http/server.ts";
import { adminClient, handler, HttpError, json, readJson } from "../_shared/security.ts";

// Alerts the admin about a new kind of crash, even when nobody has the app open.
//
// The app calls this right after public.report_crash() says a report is new. It needs
// no sign-in (crashes can happen before one), so it trusts nothing in the request but
// the report id: it alerts only for a report that exists and has not been alerted on,
// and stamps notified_at first, so each crash signature alerts at most once.
//
// Deploy with:  supabase functions deploy notify-crash --no-verify-jwt
// Secrets (set any or all):
//   ADMIN_ALERT_WEBHOOK  a Slack or Discord incoming-webhook URL (instant phone push)
//   RESEND_API_KEY + ADMIN_ALERT_EMAIL (+ optional ALERT_FROM_EMAIL)  an email per crash

const WEBHOOK = Deno.env.get("ADMIN_ALERT_WEBHOOK");
const RESEND_KEY = Deno.env.get("RESEND_API_KEY");
const ADMIN_EMAIL = Deno.env.get("ADMIN_ALERT_EMAIL");
const FROM_EMAIL = Deno.env.get("ALERT_FROM_EMAIL") ?? "NOTtEodo Alerts <onboarding@resend.dev>";

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

type Report = {
  id: string;
  kind: string;
  error_type: string | null;
  message: string | null;
  stack: string | null;
  source: string | null;
  screen: string | null;
  app_version: string | null;
  platform: string | null;
  device_info: string | null;
  user_note: string | null;
  created_at: string;
};

function summary(r: Report): { subject: string; text: string } {
  const what = r.kind === "user_report" ? "User report" : "Crash";
  const subject = `[NOTtEodo] ${what}: ${(r.error_type ?? r.user_note ?? "Unknown").slice(0, 80)}`;
  const firstFrames = (r.stack ?? "").split("\n").slice(0, 6).join("\n");
  const text = [
    `${what} in NOTtEodo ${r.app_version ?? ""}`.trim(),
    r.user_note ? `User says: ${r.user_note}` : null,
    r.error_type || r.message ? `${r.error_type ?? "Error"}: ${(r.message ?? "").slice(0, 500)}` : null,
    r.screen ? `Screen: ${r.screen}` : null,
    `Where: ${r.source ?? "app"} · ${r.platform ?? ""} · ${r.device_info ?? ""}`,
    firstFrames ? `\n${firstFrames}` : null,
    `\nOpen the admin dashboard → Crashes to triage (report ${r.id}).`,
  ].filter(Boolean).join("\n");
  return { subject, text };
}

async function sendWebhook(text: string) {
  if (!WEBHOOK) return;
  // Slack reads "text"; Discord reads "content" (max 2000 characters).
  await fetch(WEBHOOK, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ text, content: text.slice(0, 1990) }),
  }).catch((e) => console.error("[notify-crash] webhook failed", e));
}

async function sendEmail(subject: string, text: string) {
  if (!RESEND_KEY || !ADMIN_EMAIL) return;
  await fetch("https://api.resend.com/emails", {
    method: "POST",
    headers: { Authorization: `Bearer ${RESEND_KEY}`, "Content-Type": "application/json" },
    body: JSON.stringify({ from: FROM_EMAIL, to: [ADMIN_EMAIL], subject, text }),
  }).catch((e) => console.error("[notify-crash] email failed", e));
}

serve(handler(async (req) => {
  const body = await readJson(req, 512);
  const id = String(body.report_id ?? "");
  if (!UUID.test(id)) throw new HttpError(400, "A report id is required.", "BAD_REPORT_ID");

  const admin = adminClient();
  // Claim the alert atomically: only the first caller sees the row come back.
  const { data, error } = await admin
    .from("crash_reports")
    .update({ notified_at: new Date().toISOString() })
    .eq("id", id)
    .is("notified_at", null)
    .gt("created_at", new Date(Date.now() - 60 * 60 * 1000).toISOString())
    .select("id, kind, error_type, message, stack, source, screen, app_version, platform, device_info, user_note, created_at")
    .maybeSingle();
  if (error) throw new HttpError(500, "Could not read the report.", "READ_FAILED");
  if (!data) return json(req, { notified: false });

  const { subject, text } = summary(data as Report);
  await Promise.all([sendWebhook(text), sendEmail(subject, text)]);
  return json(req, { notified: true });
}));
