import { Buffer } from "node:buffer";
import { deliver, handler, type Job, signProviderJWT } from "./worker.ts";

const sample: Job = {
  id: 1,
  lease: "lease",
  post: "post",
  club_id: "campus",
  member_id: "person",
  name: "Film Club",
  title: "Screening",
  body: "Doors open at six.",
  token: "abc",
  sandbox: true,
};
function assert(test: unknown) {
  if (!test) throw new Error("assertion failed");
}

Deno.test("APNs payload, environment and recipient routing", async () => {
  for (const sandbox of [true, false]) {
    const result = await deliver(
      { ...sample, sandbox },
      "jwt",
      "bundle",
      (url, options) => {
        assert(
          String(url) ===
            "https://api." + (sandbox ? "sandbox." : "") +
              "push.apple.com/3/device/abc",
        );
        const headers = new Headers(options?.headers);
        assert(
          headers.get("apns-topic") === "bundle" &&
            headers.get("apns-push-type") === "alert",
        );
        const body = JSON.parse(String(options?.body));
        assert(
          body.account === "person" && body.club === "campus" &&
            body.aps.alert.subtitle === "Screening",
        );
        return Promise.resolve(new Response(null));
      },
    );
    assert(result === "delivered");
  }
});
Deno.test("APNs retires inactive devices and retries server failures", async () => {
  assert(
    await deliver(sample, "j", "b", () =>
      Promise.resolve(
        Response.json({ reason: "Unregistered" }, { status: 410 }),
      )) === "invalid",
  );
  assert(
    await deliver(sample, "j", "b", () =>
      Promise.resolve(
        Response.json({ reason: "ServiceUnavailable" }, { status: 503 }),
      )) === "retry",
  );
});
Deno.test("worker rejects callers without the scheduler credential", async () => {
  const response = await handler(
    new Request("https://example.invalid", { method: "POST" }),
  );
  assert(response.status === 401);
});

Deno.test("APNs provider signs a verifiable ES256 JWT with Apple key and team identifiers", async () => {
  const pair = await crypto.subtle.generateKey(
    { name: "ECDSA", namedCurve: "P-256" },
    true,
    ["sign", "verify"],
  );
  const encoded = Buffer.from(
    await crypto.subtle.exportKey("pkcs8", pair.privateKey),
  ).toString("base64");
  const pem = "-----BEGIN PRIVATE KEY-----\n" + encoded +
    "\n-----END PRIVATE KEY-----";
  const [header, claims, signature] =
    (await signProviderJWT("key", "team", pem, 100)).split(".");
  const data = (base64: string) =>
    JSON.parse(Buffer.from(base64, "base64url").toString());
  assert(data(header).kid === "key" && data(header).alg === "ES256");
  assert(data(claims).iss === "team" && data(claims).iat === 100);
  assert(
    await crypto.subtle.verify(
      { name: "ECDSA", hash: "SHA-256" },
      pair.publicKey,
      Uint8Array.from(Buffer.from(signature, "base64url")),
      new TextEncoder().encode(header + "." + claims),
    ),
  );
});
