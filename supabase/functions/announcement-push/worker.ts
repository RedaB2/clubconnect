import { timingSafeEqual } from "node:crypto";
import { Buffer } from "node:buffer";

export type Job = {
  id: number;
  lease: string;
  post: string;
  club_id: string;
  member_id: string;
  name: string;
  title: string;
  body: string;
  token: string;
  sandbox: boolean;
};
type Outcome = "delivered" | "invalid" | "retry";
const enc = new TextEncoder();
const b64 = (bytes: Uint8Array) => Buffer.from(bytes).toString("base64url");
let cachedJWT: { value: string; iat: number } | undefined;

function required(key: string): string {
  const value = Deno.env.get(key);
  if (!value) throw new Error("Missing " + key);
  return value;
}

async function providerJWT(): Promise<string> {
  const now = Math.floor(Date.now() / 1000);
  if (cachedJWT && now - cachedJWT.iat < 45 * 60) return cachedJWT.value;
  const value = await signProviderJWT(
    required("APNS_KEY_ID"),
    required("APNS_TEAM_ID"),
    required("APNS_PRIVATE_KEY"),
    now,
  );
  cachedJWT = { value, iat: now };
  return value;
}

export async function signProviderJWT(
  keyID: string,
  teamID: string,
  pem: string,
  now: number,
) {
  const header = b64(
    enc.encode(JSON.stringify({ alg: "ES256", kid: keyID })),
  );
  const claims = b64(
    enc.encode(JSON.stringify({ iss: teamID, iat: now })),
  );
  const content = header + "." + claims;
  const keyData = pem.replaceAll("\\n", "\n")
    .replace(/-----[A-Z ]+-----|\s/g, "");
  const key = await crypto.subtle.importKey(
    "pkcs8",
    Uint8Array.from(atob(keyData), (c) => c.charCodeAt(0)),
    { name: "ECDSA", namedCurve: "P-256" },
    false,
    ["sign"],
  );
  const signature = await crypto.subtle.sign(
    { name: "ECDSA", hash: "SHA-256" },
    key,
    enc.encode(content),
  );
  return content + "." + b64(new Uint8Array(signature));
}

export async function deliver(
  job: Job,
  jwt: string,
  topic: string,
  send: typeof fetch = fetch,
): Promise<Outcome> {
  const host = job.sandbox
    ? "api.sandbox.push.apple.com"
    : "api.push.apple.com";
  const response = await send("https://" + host + "/3/device/" + job.token, {
    method: "POST",
    signal: AbortSignal.timeout(8000),
    headers: {
      authorization: "bearer " + jwt,
      "apns-topic": topic,
      "apns-push-type": "alert",
      "apns-priority": "10",
      "apns-collapse-id": job.post,
      "apns-expiration": String(Math.floor(Date.now() / 1000) + 3600),
    },
    body: JSON.stringify({
      aps: {
        alert: { title: job.name, subtitle: job.title, body: job.body },
        sound: "default",
        "thread-id": job.club_id,
      },
      club: job.club_id,
      account: job.member_id,
      announcement: job.post,
    }),
  });
  if (response.ok) return "delivered";
  const error = await response.json().catch(() => ({}));
  if (response.status === 410 || error.reason === "BadDeviceToken") {
    return "invalid";
  }
  console.warn(
    "APNs rejected announcement",
    response.status,
    error.reason ?? "unknown",
  );
  return "retry";
}

async function rpc(name: string, body: unknown) {
  // Secret keys go in apikey. Only legacy service_role JWTs belong in Authorization.
  const modern: unknown =
    JSON.parse(Deno.env.get("SUPABASE_SECRET_KEYS") ?? "{}").default;
  const key = typeof modern === "string" && modern.length > 0
    ? modern
    : required("SUPABASE_SERVICE_ROLE_KEY");
  const headers = new Headers({
    apikey: key,
    "content-type": "application/json",
  });
  if (!key.startsWith("sb_secret_")) {
    headers.set("Authorization", "Bearer " + key);
  }
  const response = await fetch(
    required("SUPABASE_URL") + "/rest/v1/rpc/" + name,
    {
      method: "POST",
      signal: AbortSignal.timeout(8000),
      headers,
      body: JSON.stringify(body),
    },
  );
  if (!response.ok) throw new Error(name + " failed (" + response.status + ")");
  return response;
}

async function finish(job: Job, outcome: Outcome): Promise<boolean> {
  for (let attempt = 0; attempt < 2; attempt++) {
    try {
      await rpc("finish_announcement_push", {
        delivery: job.id,
        claim: job.lease,
        outcome,
      });
      return true;
    } catch (error) {
      console.warn(
        "Could not record delivery",
        job.id,
        error instanceof Error ? error.message : "unknown error",
      );
    }
  }
  return false;
}

export async function handler(req: Request) {
  if (req.method !== "POST") return new Response(null, { status: 405 });
  const secret = Deno.env.get("ANNOUNCEMENT_WORKER_SECRET");
  const input = enc.encode(req.headers.get("authorization") ?? "");
  const expected = enc.encode("Bearer " + secret);
  if (
    !secret || input.length !== expected.length ||
    !timingSafeEqual(input, expected)
  ) {
    return new Response(null, { status: 401 });
  }
  try {
    const topic = required("APNS_TOPIC");
    const token = await providerJWT();
    const deadline = Date.now() + 50_000;
    let processed = 0;
    // Each claim is one batch, sent at once. Anything unclaimed waits for the next run.
    while (Date.now() < deadline) {
      const jobs: Job[] = await (await rpc("take_announcement_pushes", {}))
        .json();
      if (jobs.length === 0) break;
      const recorded = await Promise.all(
        jobs.map(async (job) =>
          finish(
            job,
            await deliver(job, token, topic).catch((): Outcome => "retry"),
          )
        ),
      );
      processed += jobs.length;
      // Without a recorded outcome a sent alert may repeat, so stop claiming more.
      if (recorded.includes(false)) {
        throw new Error("Delivery outcomes could not be recorded");
      }
    }
    return Response.json({ processed });
  } catch (error) {
    console.error(
      "Announcement worker failed",
      error instanceof Error ? error.message : "unknown error",
    );
    return Response.json({ error: "Delivery unavailable" }, { status: 503 });
  }
}
