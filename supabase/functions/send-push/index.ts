// send-push: delivers one `public.notification` row through Firebase Cloud
// Messaging (issue #98).
//
// Called by the `send_push` trigger (pg_net) with the body a Database Webhook
// would send: { type: "INSERT", table: "notification", record: {...} }.
// It sends the notification to every `device_token` of the recipient through
// the FCM HTTP v1 API, deletes the tokens FCM no longer knows, and stamps
// `sent_at`.
//
// Deploy with `supabase functions deploy send-push --no-verify-jwt` (the
// caller is the database, which has no user JWT) and set these secrets:
//   PUSH_SECRET                same value as the Vault secret `push_secret`
//   FIREBASE_SERVICE_ACCOUNT   the service account JSON key, as one line
// SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY are provided by Supabase.

import { createClient } from "npm:@supabase/supabase-js@2";

/** Android channel the app creates; keep in step with AndroidManifest.xml. */
const ANDROID_CHANNEL_ID = "gathermap_default";

interface NotificationRow {
  id: string;
  recipient_id: string;
  kind: string;
  title: string;
  body: string;
  data: Record<string, unknown> | null;
  dedupe_key: string;
}

interface ServiceAccount {
  project_id: string;
  client_email: string;
  private_key: string;
}

Deno.serve(async (request) => {
  if (request.method !== "POST") {
    return json({ error: "method_not_allowed" }, 405);
  }

  const secret = Deno.env.get("PUSH_SECRET");
  if (!secret || request.headers.get("x-push-secret") !== secret) {
    return json({ error: "unauthorized" }, 401);
  }

  let row: NotificationRow;
  try {
    const payload = await request.json();
    row = payload?.record as NotificationRow;
    if (!row?.id || !row?.recipient_id) throw new Error("no record");
  } catch {
    return json({ error: "bad_request" }, 400);
  }

  const serviceAccountJson = Deno.env.get("FIREBASE_SERVICE_ACCOUNT");
  if (!serviceAccountJson) {
    return json({ error: "firebase_not_configured" }, 500);
  }
  const account = JSON.parse(serviceAccountJson) as ServiceAccount;

  const supabase = createClient(
    Deno.env.get("SUPABASE_URL")!,
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
    { auth: { persistSession: false } },
  );

  const { data: tokens, error } = await supabase
    .from("device_token")
    .select("token")
    .eq("user_id", row.recipient_id);
  if (error) return json({ error: error.message }, 500);
  if (!tokens || tokens.length === 0) {
    await markSent(supabase, row.id);
    return json({ sent: 0, devices: 0 });
  }

  const accessToken = await googleAccessToken(account);
  const data = stringMap(row.data);

  let sent = 0;
  const stale: string[] = [];
  await Promise.all(
    tokens.map(async ({ token }: { token: string }) => {
      const response = await fetch(
        `https://fcm.googleapis.com/v1/projects/${account.project_id}/messages:send`,
        {
          method: "POST",
          headers: {
            Authorization: `Bearer ${accessToken}`,
            "Content-Type": "application/json",
          },
          body: JSON.stringify({
            message: {
              token,
              notification: { title: row.title, body: row.body },
              data,
              android: {
                priority: "high",
                notification: {
                  channel_id: ANDROID_CHANNEL_ID,
                  // Same subject, same tag: a newer one replaces the older.
                  tag: row.dedupe_key,
                },
              },
            },
          }),
        },
      );
      if (response.ok) {
        sent++;
        return;
      }
      const failure = await response.text();
      if (isStaleToken(response.status, failure)) {
        stale.push(token);
      } else {
        console.error(`FCM ${response.status}: ${failure}`);
      }
    }),
  );

  if (stale.length > 0) {
    await supabase.from("device_token").delete().in("token", stale);
  }
  await markSent(supabase, row.id);
  return json({ sent, devices: tokens.length, removed: stale.length });
});

/** A token FCM will never deliver to again (app removed, token rotated). */
function isStaleToken(status: number, body: string): boolean {
  if (status === 404) return true;
  return status === 400 &&
    (body.includes("UNREGISTERED") ||
      body.includes("registration token is not a valid FCM registration token"));
}

// deno-lint-ignore no-explicit-any
async function markSent(supabase: any, id: string) {
  await supabase
    .from("notification")
    .update({ sent_at: new Date().toISOString() })
    .eq("id", id);
}

/** FCM data payloads only take string values. */
function stringMap(data: Record<string, unknown> | null): Record<string, string> {
  const out: Record<string, string> = {};
  for (const [key, value] of Object.entries(data ?? {})) {
    if (value === null || value === undefined) continue;
    out[key] = typeof value === "string" ? value : JSON.stringify(value);
  }
  return out;
}

/**
 * OAuth access token for the FCM API, from the service account: a JWT signed
 * with its private key (RS256), exchanged at Google's token endpoint.
 */
async function googleAccessToken(account: ServiceAccount): Promise<string> {
  const now = Math.floor(Date.now() / 1000);
  const header = { alg: "RS256", typ: "JWT" };
  const claims = {
    iss: account.client_email,
    scope: "https://www.googleapis.com/auth/firebase.messaging",
    aud: "https://oauth2.googleapis.com/token",
    iat: now,
    exp: now + 3600,
  };
  const unsigned = `${base64Url(JSON.stringify(header))}.${
    base64Url(JSON.stringify(claims))
  }`;

  const key = await crypto.subtle.importKey(
    "pkcs8",
    pemToDer(account.private_key),
    { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const signature = await crypto.subtle.sign(
    "RSASSA-PKCS1-v1_5",
    key,
    new TextEncoder().encode(unsigned),
  );
  const assertion = `${unsigned}.${base64Url(new Uint8Array(signature))}`;

  const response = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion,
    }),
  });
  if (!response.ok) {
    throw new Error(`Google token: ${response.status} ${await response.text()}`);
  }
  const { access_token } = await response.json();
  return access_token as string;
}

function pemToDer(pem: string): ArrayBuffer {
  const base64 = pem
    .replace(/-----BEGIN PRIVATE KEY-----/, "")
    .replace(/-----END PRIVATE KEY-----/, "")
    .replace(/\\n/g, "")
    .replace(/\s+/g, "");
  const binary = atob(base64);
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i++) bytes[i] = binary.charCodeAt(i);
  return bytes.buffer;
}

function base64Url(input: string | Uint8Array): string {
  const bytes = typeof input === "string"
    ? new TextEncoder().encode(input)
    : input;
  let binary = "";
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}
