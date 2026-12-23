import { Buffer } from "node:buffer";
import { PKPass } from "passkit-generator";
import icons from "./icons.json" with { type: "json" };

function fail(message: string, status: number) {
  return Response.json({ message }, {
    status,
    headers: { "Cache-Control": "no-store" },
  });
}

function signingMaterial(name: string) {
  const value = Deno.env.get(name);
  if (!value) throw new Error("Missing Wallet signing configuration");
  return Buffer.from(value, "base64");
}

export function signMemberPass(member: { name: string; code: string }) {
  if (!/^[0-9A-F]{16}$/.test(member.code) || !member.name) {
    throw new Error("Invalid member pass");
  }
  const pass = new PKPass(
    Object.fromEntries(
      Object.entries(icons).map((
        [name, data],
      ) => [name, Buffer.from(data, "base64")]),
    ),
    {
      wwdr: signingMaterial("WALLET_WWDR_CERT_B64"),
      signerCert: signingMaterial("WALLET_SIGNER_CERT_B64"),
      signerKey: signingMaterial("WALLET_SIGNER_KEY_B64"),
    },
    {
      formatVersion: 1,
      passTypeIdentifier: "pass.com.redaboutayeb.clubconnect",
      teamIdentifier: "AD6Q827Z79",
      serialNumber: "member-" + member.code,
      organizationName: "CampuSync",
      logoText: "CampuSync",
      description: "CampuSync member pass",
      sharingProhibited: true,
      foregroundColor: "rgb(33, 30, 28)",
      backgroundColor: "rgb(248, 245, 239)",
      labelColor: "rgb(101, 66, 51)",
    },
  );
  pass.type = "generic";
  pass.primaryFields.push({
    key: "member",
    label: "MEMBER",
    value: member.name,
  });
  pass.backFields.push({
    key: "checkin",
    label: "Event check-in",
    value:
      "Show this pass at any of your club events. Organizers can check your RSVP for the event at the door.",
  });
  pass.setBarcodes({
    format: "PKBarcodeFormatQR",
    message: "campusync:member:1:" + member.code,
    messageEncoding: "iso-8859-1",
    altText: member.code.match(/.{4}/g)!.join("-"),
  });
  return new Response(new Uint8Array(pass.getAsBuffer()), {
    headers: {
      "Content-Type": "application/vnd.apple.pkpass",
      "Content-Disposition": 'attachment; filename="CampuSync-member.pkpass"',
      "Cache-Control": "private, no-store",
    },
  });
}

export async function handleRequest(request: Request) {
  if (request.method !== "POST") return fail("Use POST.", 405);
  const authorization = request.headers.get("Authorization");
  if (!authorization?.match(/^Bearer [^\s]+$/i)) {
    return fail("Sign in to add your member pass.", 401);
  }
  try {
    const url = Deno.env.get("SUPABASE_URL");
    const apiKey = Deno.env.get("SUPABASE_ANON_KEY") ??
      JSON.parse(Deno.env.get("SUPABASE_PUBLISHABLE_KEYS") || "{}").default;
    if (!url || !apiKey) return fail("Wallet signing is unavailable.", 503);
    // Only the verified caller's own database credential is signed. Never accept a code, name, or serial from the client.
    const response = await fetch(`${url}/rest/v1/rpc/my_member_pass`, {
      method: "POST",
      headers: {
        Authorization: authorization,
        apikey: apiKey,
        "Content-Type": "application/json",
      },
      body: "{}",
    });
    if ([401, 403].includes(response.status)) {
      return fail("A signed-in member account is required.", response.status);
    }
    if (!response.ok) {
      return fail("Member passes are temporarily unavailable.", 503);
    }
    return signMemberPass(await response.json());
  } catch {
    return fail("Wallet signing is temporarily unavailable.", 503);
  }
}
