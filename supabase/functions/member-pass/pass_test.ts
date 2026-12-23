import { strict as assert } from "node:assert";
import { Buffer } from "node:buffer";
import { createHash } from "node:crypto";
import { handleRequest, signMemberPass } from "./pass.ts";

Deno.test("unsigned requests cannot issue a member pass", async () => {
  const response = await handleRequest(
    new Request("http://localhost/member-pass", { method: "POST" }),
  );
  assert.equal(response.status, 401);
});

Deno.test("generic Wallet archive has stable identity, matching QR and a valid detached signature", async () => {
  // Throwaway certificates exercise the signer; Apple-issued credentials remain exclusively on the server.
  const cwd = await Deno.makeTempDir();
  const signEnv = [
    "WALLET_SIGNER_CERT_B64",
    "WALLET_SIGNER_KEY_B64",
    "WALLET_WWDR_CERT_B64",
  ];
  const previous = signEnv.map((name) => Deno.env.get(name));
  async function run(program: string, ...args: string[]) {
    const result = await new Deno.Command(program, { cwd, args }).output();
    assert.equal(result.code, 0, new TextDecoder().decode(result.stderr));
    return new TextDecoder().decode(result.stdout);
  }

  try {
    await run(
      "openssl",
      "req",
      "-x509",
      "-newkey",
      "rsa:2048",
      "-nodes",
      "-days",
      "1",
      "-subj",
      "/CN=Test WWDR",
      "-keyout",
      "ca.key",
      "-out",
      "ca.pem",
    );
    await run(
      "openssl",
      "req",
      "-newkey",
      "rsa:2048",
      "-nodes",
      "-subj",
      "/CN=Test Member Pass",
      "-keyout",
      "signer.key",
      "-out",
      "signer.csr",
    );
    await run(
      "openssl",
      "x509",
      "-req",
      "-in",
      "signer.csr",
      "-CA",
      "ca.pem",
      "-CAkey",
      "ca.key",
      "-CAcreateserial",
      "-days",
      "1",
      "-out",
      "signer.pem",
    );
    for (
      const [index, file] of ["signer.pem", "signer.key", "ca.pem"].entries()
    ) {
      Deno.env.set(
        signEnv[index],
        Buffer.from(await Deno.readFile(cwd + "/" + file)).toString("base64"),
      );
    }

    const member = { name: "Test Member", code: "B9172800BA5ED839" };
    for (const name of [member.name, "Updated Name"]) {
      const response = signMemberPass({ ...member, name });
      assert.equal(
        response.headers.get("content-type"),
        "application/vnd.apple.pkpass",
      );
      await Deno.writeFile(
        cwd + "/member.pkpass",
        new Uint8Array(await response.arrayBuffer()),
      );
      await run("unzip", "-o", "member.pkpass");
      const pass = JSON.parse(await Deno.readTextFile(cwd + "/pass.json"));
      assert.equal(pass.serialNumber, "member-" + member.code);
      assert.equal(pass.generic.primaryFields[0].value, name);
      assert.equal(
        pass.barcodes[0].message,
        "campusync:member:1:" + member.code,
      );
      assert.equal(pass.barcodes[0].format, "PKBarcodeFormatQR");
      assert.equal(pass.expirationDate, undefined);
      const manifest = JSON.parse(
        await Deno.readTextFile(cwd + "/manifest.json"),
      );
      for (const [file, hash] of Object.entries(manifest)) {
        assert.equal(
          createHash("sha1").update(await Deno.readFile(cwd + "/" + file))
            .digest("hex"),
          hash,
        );
      }
      await run(
        "openssl",
        "smime",
        "-verify",
        "-binary",
        "-inform",
        "DER",
        "-in",
        "signature",
        "-content",
        "manifest.json",
        "-noverify",
        "-out",
        "verified",
      );
    }
  } finally {
    for (const [index, name] of signEnv.entries()) {
      if (previous[index] === undefined) Deno.env.delete(name);
      else Deno.env.set(name, previous[index]!);
    }
    await Deno.remove(cwd, { recursive: true });
  }
});
