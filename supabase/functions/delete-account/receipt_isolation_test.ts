// Run the registered Edge handler and real client against an in-memory HTTP
// boundary. No listening socket, external account, or network permission.
function check(value: unknown, message: string): asserts value {
  if (!value) throw Error(message);
}

Deno.test("delete-account receipt isolation", async (t) => {
  const owner = crypto.randomUUID();
  const user = { id: owner, email: "a@example.invalid", is_anonymous: false };
  const token = "a".repeat(64);
  const worker = "b".repeat(64);
  const url = "https://deletion-fixture.invalid";
  const env: Record<string, string> = {
    SUPABASE_URL: url,
    SUPABASE_SERVICE_ROLE_KEY: "fixture",
    ACCOUNT_DELETION_WORKER_TOKEN: worker,
  };
  const originalEnv = Deno.env.get;
  const originalServe = Deno.serve;
  const originalFetch = globalThis.fetch;
  let handler!: (req: Request) => Promise<Response>;
  try {
    Deno.env.get = (name) => env[name];
    Object.defineProperty(Deno, "serve", {
      value: (fn: typeof handler) => {
        handler = fn;
      },
    });
    await import("./index.ts");
    for (
      const scenario of [
        "normal deletion",
        "failure and receipt retry",
        "idle worker",
      ]
    ) {
      await t.step(scenario, async () => {
        const id = crypto.randomUUID();
        const bId = crypto.randomUUID();
        const old = {
          state: "completed",
          completedAt: Date.now() - 2 * 86400000,
        };
        const jobs = new Map([[bId, { ...old }]]);
        let failPurge = scenario === "failure and receipt retry";
        let removed = 0;
        let hash: string | undefined;
        globalThis.fetch = async (input, init) => {
          const req = new Request(input, init);
          const path = new URL(req.url).pathname;
          check(new URL(req.url).origin === url, "unexpected target");
          const body = await req.text();
          const args = body ? JSON.parse(body) : {};
          const reply = (data: unknown, status = 200) =>
            Response.json(data, { status });
          if (path === "/auth/v1/user") return reply(user);
          if (path === "/auth/v1/token") {
            check(
              args.password === "fixture-password" && args.email === user.email,
              "reauthentication",
            );
            return reply({
              user,
              access_token: "fixture-session",
              refresh_token: "fixture-refresh",
              expires_in: 3600,
              token_type: "bearer",
            });
          }
          if (path === "/auth/v1/logout") {
            return new Response(null, { status: 204 });
          }
          if (path === "/auth/v1/admin/users/" + owner) {
            if (req.method === "DELETE") removed++;
            else check(req.method === "PUT", "unexpected Auth mutation");
            return reply(user);
          }
          const rpc = path.replace("/rest/v1/rpc/account_deletion_", "");
          if (rpc === "prune_receipts") {
            for (const [key, job] of jobs) {
              if (
                job.state === "completed" &&
                job.completedAt < Date.now() - 86400000
              ) jobs.delete(key);
            }
            return reply(null);
          }
          if (rpc === "worker_claim") return reply({ state: "idle" });
          check(args.p_id === id, "RPC must target A's job: " + rpc);
          switch (rpc) {
            case "request":
              check(args.p_owner === owner, "job owner");
              hash = args.p_hash;
              jobs.set(id, { state: "pending", completedAt: 0 });
              return reply({ state: "pending" });
            case "claim":
              check(
                hash && args.p_hash === hash,
                "retry must use the original receipt",
              );
              return reply({ owner, state: jobs.get(id)?.state });
            case "objects":
              return reply([]);
            case "replay_load":
              return reply({ context: { state: "not_required" } });
            case "purge":
              if (failPurge) {
                failPurge = false;
                return reply({ code: "fixture_failure" }, 400);
              }
              return reply("purged");
            case "complete":
              jobs.set(id, { state: "completed", completedAt: Date.now() });
              return reply(null);
            case "progress":
            case "failed":
            case "release":
              return reply(null);
            default:
              throw Error("unexpected RPC: " + rpc);
          }
        };
        const call = async (action: string) => {
          const result = await handler(
            new Request(url, {
              method: "POST",
              headers: action === "worker"
                ? { "x-driveit-deletion-worker": worker }
                : action === "request"
                ? { authorization: "Bearer fixture-user" }
                : {},
              body: JSON.stringify({
                action,
                requestId: id,
                receiptToken: token,
                expectedOwner: owner,
                confirm: "DELETE_MY_ACCOUNT",
                password: "fixture-password",
              }),
            }),
          );
          const data = await result.json();
          check(
            JSON.stringify(jobs.get(bId)) === JSON.stringify(old),
            "B's expired completed receipt changed",
          );
          return [result.status, data.state ?? data.error].join(" ");
        };
        if (scenario === "idle worker") {
          check(await call("worker") === "200 idle", "worker idle");
        } else {
          check(await call("request") === "202 pending", "request accepted");
          if (failPurge) {
            check(
              await call("run") === "503 deletion_not_completed",
              "failure is not completion",
            );
            check(
              jobs.get(id)?.state === "pending" && !removed,
              "receipt remains retryable",
            );
          }
          check(await call("run") === "200 completed", "delete A");
          check(
            await call("run") === "200 completed" && removed === 1,
            "completed receipt replay",
          );
        }
      });
    }
  } finally {
    globalThis.fetch = originalFetch;
    Deno.env.get = originalEnv;
    Object.defineProperty(Deno, "serve", { value: originalServe });
  }
});
