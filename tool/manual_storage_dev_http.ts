import {
  canonicalJson,
  canonicalSha256,
  expectedDriveUpsertKey,
  ownerScope,
  sha256Hex,
} from "../supabase/phase8-dev/supabase/functions/_shared/common.ts";
import { cloudFixture } from "../supabase/prod/tests/hosted_drive_fixture.ts";
const base = "https://viqngnjfgknpxtoapzcg.supabase.co";
const names = ["KEY", "A_EMAIL", "A_PASSWORD", "B_EMAIL", "B_PASSWORD"];
const values = names.map((n) => Deno.env.get("DRIVEIT_STORAGE_" + n) ?? "");
if (values.some((v) => !v) || !values[0].startsWith("sb_publishable_")) {
  console.log(
    "BLOCKED: approved local publishable key and A/B credentials required",
  );
  Deno.exit(2);
}
const [key, emailA, passwordA, emailB, passwordB] = values;
const headers = (token: string) => ({
  apikey: key,
  ...(token ? { authorization: `Bearer ${token}` } : {}),
  "content-type": "application/json",
});
function check(ok: unknown, code: string): asserts ok {
  if (!ok) throw Error(code);
}
async function req(path: string, token: string, body?: unknown) {
  const r = await fetch(base + path, {
    method: body === undefined ? "GET" : "POST",
    headers: headers(token),
    body: body === undefined ? undefined : JSON.stringify(body),
    signal: AbortSignal.timeout(60000),
  });
  return { status: r.status, body: await r.json() };
}
async function login(email: string, password: string) {
  const r = await req("/auth/v1/token?grant_type=password", "", {
    email,
    password,
  });
  check(r.status === 200 && r.body.access_token, "auth_login_failed");
  const v = await req("/auth/v1/user", r.body.access_token);
  check(
    v.status === 200 && v.body.id === r.body.user.id,
    "server_identity_failed",
  );
  return { token: r.body.access_token as string, id: v.body.id as string };
}
async function invoke(name: string, token: string, body: unknown) {
  return req("/functions/v1/" + name, token, body);
}
function hidden(r: { status: number; body: any }) {
  return [400, 404].includes(r.status) &&
    String(r.body.statusCode ?? 404) === "404" &&
    (r.body.error === "not_found" || r.body.code === "NoSuchKey" ||
      r.body.message === "Object not found");
}
try {
  const a = await login(emailA, passwordA), b = await login(emailB, passwordB);
  check(a.id !== b.id, "accounts_must_differ");
  const source = crypto.randomUUID(),
    payload = cloudFixture(
      a.id,
      source,
      "storage-proof-" + crypto.randomUUID(),
    );
  const mutation = {
    version: 2,
    kind: "driveUpsert",
    ownerId: a.id,
    ownerScope: ownerScope(a.id),
    sourceIdentity: source,
    idempotencyKey: await expectedDriveUpsertKey(a.id, source),
    payloadFingerprint: await canonicalSha256(payload),
    payload,
  };
  const bytes = new TextEncoder().encode(canonicalJson(mutation));
  const objectHash = await sha256Hex(bytes);
  const begin = await invoke("phase8-drive-begin", a.token, {
    ownerId: a.id,
    ownerScope: mutation.ownerScope,
    sourceIdentity: source,
    idempotencyKey: mutation.idempotencyKey,
    contractVersion: 2,
    payloadFingerprint: mutation.payloadFingerprint,
    objectSha256: objectHash,
    objectBytes: bytes.length,
  });
  check(begin.status === 200 && begin.body.intentId, "begin_failed");
  const path = `${a.id}/${begin.body.intentId}/envelope.json`,
    missing = `${a.id}/${crypto.randomUUID()}/envelope.json`;
  const upload = await fetch(
    base + "/storage/v1/object/phase8-drive-staging/" + path,
    {
      method: "POST",
      headers: headers(a.token),
      body: bytes,
      signal: AbortSignal.timeout(60000),
    },
  );
  check(upload.ok, "upload_failed");
  await upload.arrayBuffer();
  const ack = await invoke("phase8-drive-finalize", a.token, {
    intentId: begin.body.intentId,
  });
  check(ack.status === 200, "finalize_failed");
  async function feed(token: string, owner: string, expectPresent: boolean) {
    let cursor: string | undefined, found = false;
    for (let i = 0; i < 30; i++) {
      const r = await invoke(
        "phase8-drive-download",
        token,
        cursor
          ? { action: "page", cursor, limit: 100 }
          : { action: "begin", limit: 100 },
      );
      check(r.status === 200, "official_download_failed");
      for (const row of r.body.changes) {
        check(row.mutation.ownerId === owner, "foreign_owner_visible");
        if (row.mutation.sourceIdentity === source) {
          check(
            canonicalJson(row.mutation) === canonicalJson(mutation),
            "canonical_mismatch",
          );
          check(
            await canonicalSha256(row.mutation.payload) ===
              mutation.payloadFingerprint,
            "fingerprint_mismatch",
          );
          found = true;
        }
      }
      if (!r.body.hasMore) {
        check(found === expectPresent, "official_isolation_failed");
        return;
      }
      cursor = r.body.nextCursor;
    }
    throw Error("pagination_incomplete");
  }
  await feed(a.token, a.id, true);
  const existing = await req(
    "/storage/v1/object/phase8-drive-staging/" + path,
    b.token,
  );
  const absent = await req(
    "/storage/v1/object/phase8-drive-staging/" + missing,
    b.token,
  );
  check(
    hidden(existing) && hidden(absent),
    "raw_read_not_expected_masked_denial",
  );
  await feed(b.token, b.id, false);
  await feed(a.token, a.id, true);
  const result = {
    project: "viqngnjfgknpxtoapzcg",
    httpAB: "PASS",
    officialA_before_after: "PASS",
    canonicalHash: "PASS",
    officialB: "PASS",
    existingDenied: "PASS",
    missingDenied: "PASS",
    existingPathHash: await sha256Hex(new TextEncoder().encode(path)),
    missingPathHash: await sha256Hex(new TextEncoder().encode(missing)),
    objectSha256: objectHash,
    existingHttp: existing.status,
    existingBodyStatus: existing.body.statusCode,
    missingHttp: absent.status,
    device: false,
    cleanup: "synthetic finalized drive retained; no account deletion",
  };
  await Deno.writeTextFile(
    "tmp/dev_storage_acceptance_result.json",
    JSON.stringify(result, null, 2),
  );
  console.log(
    "PASS: real DEV A/B HTTP before/after + masked/missing controls; verify catalog existence using result path hashes",
  );
} catch (e) {
  console.log(
    "FAIL: " +
      (e instanceof Error && /^[a-z_]+$/.test(e.message)
        ? e.message
        : "request_failed_details_suppressed"),
  );
  Deno.exit(1);
}
