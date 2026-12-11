import { describe, it, before, after } from "node:test";
import assert from "node:assert/strict";
import { mkdtemp, writeFile, readFile, rm } from "node:fs/promises";
import { tmpdir } from "node:os";
import { resolve } from "node:path";
import type { BridgeOptions, BridgeResponse } from "../src/bridge.js";

describe("bridge JSON contract", () => {
  it("parses ok response", () => {
    const raw = '{"status":"ok","data":{"calendars":[]}}';
    const parsed: BridgeResponse = JSON.parse(raw);
    assert.equal(parsed.status, "ok");
    assert.deepEqual(parsed.data, { calendars: [] });
    assert.equal(parsed.error, undefined);
  });

  it("parses error response", () => {
    const raw = '{"status":"error","error":"access denied"}';
    const parsed: BridgeResponse = JSON.parse(raw);
    assert.equal(parsed.status, "error");
    assert.equal(parsed.error, "access denied");
    assert.equal(parsed.data, undefined);
  });

  it("rejects invalid JSON", () => {
    assert.throws(() => JSON.parse("not json"), SyntaxError);
  });

  it("handles empty data field", () => {
    const raw = '{"status":"ok","data":null}';
    const parsed: BridgeResponse = JSON.parse(raw);
    assert.equal(parsed.status, "ok");
    assert.equal(parsed.data, null);
  });
});

describe("BridgeOptions shape", () => {
  it("accepts timeoutMs override", () => {
    const opts: BridgeOptions = { timeoutMs: 120_000 };
    assert.equal(opts.timeoutMs, 120_000);
  });

  it("accepts maxOutputBytes override", () => {
    const opts: BridgeOptions = { maxOutputBytes: 1024 };
    assert.equal(opts.maxOutputBytes, 1024);
  });

  it("allows empty options (uses default timeout)", () => {
    const opts: BridgeOptions = {};
    assert.equal(opts.timeoutMs, undefined);
    assert.equal(opts.maxOutputBytes, undefined);
  });
});

// Regression test for the v0.6.1 gap that re-froze Mail.app: when the bridge
// timeout fires, SIGTERM is sent to the process group, and SIGKILL is
// scheduled 2s later. The Swift bridge has no SIGTERM handler and dies
// immediately, which previously caused settle() to clear the SIGKILL timer
// before it fired — orphaning any osascript grandchild that was blocked on
// an Apple Event to Mail.app/Notes.app. The fix keeps the SIGKILL alive
// once escalation has begun so the whole group is reaped.
describe("bridge timeout: SIGKILL reaches grandchildren after parent exits on SIGTERM", () => {
  let tmpDir: string;
  let stubBin: string;
  let pidFile: string;
  let savedEnvBin: string | undefined;

  before(async () => {
    tmpDir = await mkdtemp(resolve(tmpdir(), "orchard-bridge-test-"));
    stubBin = resolve(tmpDir, "stub-bridge.sh");
    pidFile = resolve(tmpDir, "grandchild.pid");
    // Stub bridge: fork a stubborn grandchild that genuinely ignores SIGTERM
    // (perl's $SIG{TERM}="IGNORE" maps to SIG_IGN, which the kernel honors —
    // unlike bash's `trap '' TERM`, which only protects the bash process and
    // not its `sleep` child) and record its PID, then sleep so the bridge
    // itself remains alive until the test-side timeout fires. Models the
    // production case where Swift dies fast on SIGTERM but osascript is
    // wedged in a Mach RPC to Mail.app/Notes.app.
    const perlOneLiner =
      `$SIG{TERM}="IGNORE"; open(F,">","${pidFile}") or die; ` +
      `print F $$; close(F); sleep 30;`;
    // Detach the grandchild's stdio (`</dev/null >/dev/null 2>&1`) so it does
    // NOT inherit the bridge's stdout/stderr pipe ends. Production matches:
    // Swift's Foundation.Process gives osascript its own Pipe() so when Swift
    // dies, Node sees the bridge's pipes close immediately. Without detaching
    // here, the test would never reach the buggy code path because the close
    // event would be gated on perl exiting.
    const script = [
      "#!/bin/bash",
      `/usr/bin/perl -e '${perlOneLiner}' </dev/null >/dev/null 2>&1 &`,
      "sleep 30",
    ].join("\n") + "\n";
    await writeFile(stubBin, script, { mode: 0o755 });
    savedEnvBin = process.env.APPLE_BRIDGE_BIN;
    process.env.APPLE_BRIDGE_BIN = stubBin;
  });

  after(async () => {
    if (savedEnvBin === undefined) delete process.env.APPLE_BRIDGE_BIN;
    else process.env.APPLE_BRIDGE_BIN = savedEnvBin;
    await rm(tmpDir, { recursive: true, force: true });
  });

  it("SIGKILLs a SIGTERM-ignoring grandchild after the parent has already exited", async () => {
    const { callBridge } = await import("../src/bridge.js");

    const result = await callBridge(["doctor"], { timeoutMs: 500 });
    assert.equal(result.status, "error");

    let grandPid: number | undefined;
    for (let i = 0; i < 40; i++) {
      try {
        const raw = await readFile(pidFile, "utf8");
        const n = parseInt(raw.trim(), 10);
        if (Number.isFinite(n) && n > 0) { grandPid = n; break; }
      } catch { /* file may not exist yet */ }
      await new Promise((r) => setTimeout(r, 50));
    }
    assert.ok(grandPid, "stub grandchild should have recorded its PID");

    // SIGKILL grace is 2s; wait a bit longer so it has time to fire and reap.
    await new Promise((r) => setTimeout(r, 3000));

    let alive = false;
    try { process.kill(grandPid!, 0); alive = true; } catch { /* ESRCH -> dead */ }
    if (alive) {
      // Defensive cleanup so a failing test doesn't leak a 30s sleeper.
      try { process.kill(grandPid!, "SIGKILL"); } catch { /* */ }
    }
    assert.equal(alive, false, `grandchild ${grandPid} should have been SIGKILLed once the bridge timed out`);
  });
});

describe("preferApp routing", () => {
  let tmpDir: string;
  let savedBin: string | undefined;
  let savedApp: string | undefined;

  before(async () => {
    tmpDir = await mkdtemp(resolve(tmpdir(), "orchard-prefer-app-"));
    const stubBin = resolve(tmpDir, "stub-bridge");
    await writeFile(
      stubBin,
      `#!/bin/sh\necho '{"status":"ok","data":{"via":"direct"}}'\n`,
      { mode: 0o755 }
    );
    savedBin = process.env.APPLE_BRIDGE_BIN;
    savedApp = process.env.APPLE_BRIDGE_APP;
    process.env.APPLE_BRIDGE_BIN = stubBin;
  });

  after(async () => {
    if (savedBin === undefined) delete process.env.APPLE_BRIDGE_BIN;
    else process.env.APPLE_BRIDGE_BIN = savedBin;
    if (savedApp === undefined) delete process.env.APPLE_BRIDGE_APP;
    else process.env.APPLE_BRIDGE_APP = savedApp;
    await rm(tmpDir, { recursive: true, force: true });
  });

  it("keeps an APPLE_BRIDGE_BIN override instead of the default app bundle", async () => {
    delete process.env.APPLE_BRIDGE_APP;
    const { callBridge } = await import("../src/bridge.js");
    const result = await callBridge(["doctor"], { preferApp: true });
    assert.deepEqual(result, { status: "ok", data: { via: "direct" } });
  });

  it("falls back to the direct binary when the app bundle is missing", async () => {
    process.env.APPLE_BRIDGE_APP = resolve(tmpDir, "Missing.app");
    const { callBridge } = await import("../src/bridge.js");
    const result = await callBridge(["doctor"], { preferApp: true });
    assert.deepEqual(result, { status: "ok", data: { via: "direct" } });
  });

  it("runs system doctor through the app bundle", async () => {
    const { OPERATION_PROFILES } = await import("../src/safety.js");
    assert.equal(OPERATION_PROFILES.systemDoctor.preferApp, true);
  });

  it("sends every AppleEvents profile through the app bundle (#27)", async () => {
    // Reason: these profiles run osascript; outside AppleBridge.app the
    // Automation grant would belong to node or claude.
    const { OPERATION_PROFILES } = await import("../src/safety.js");
    const appleEvents = [
      "contactsWrite", "keynote", "mailMetadata", "mailScan", "mailExport",
      "mailExportBatch", "mailWrite", "mailStatus", "mailMove", "notes",
      "numbers", "pages", "systemDoctor",
    ] as const;
    for (const name of appleEvents) {
      assert.equal(OPERATION_PROFILES[name].preferApp, true, name);
    }
    const profiles = OPERATION_PROFILES as Record<string, { name: string; preferApp?: boolean }>;
    for (const [key, profile] of Object.entries(profiles)) {
      if (profile.name.startsWith("mail.")) assert.equal(profile.preferApp, true, key);
    }
  });
});

describe("app bundle output handling", () => {
  let tmpDir: string;
  let saved: Record<string, string | undefined>;

  async function withOpenStub(body: string): Promise<void> {
    const stub = resolve(tmpDir, "open");
    await writeFile(stub, `#!/bin/sh\nfor a; do out="$a"; done\n${body}\n`, { mode: 0o755 });
  }

  before(async () => {
    tmpDir = await mkdtemp(resolve(tmpdir(), "orchard-open-stub-"));
    saved = {
      PATH: process.env.PATH,
      APPLE_BRIDGE_BIN: process.env.APPLE_BRIDGE_BIN,
      APPLE_BRIDGE_APP: process.env.APPLE_BRIDGE_APP,
    };
    process.env.PATH = `${tmpDir}:${process.env.PATH}`;
    process.env.APPLE_BRIDGE_BIN = resolve(tmpDir, "unused-bin");
    process.env.APPLE_BRIDGE_APP = tmpDir;
  });

  after(async () => {
    for (const [key, value] of Object.entries(saved)) {
      if (value === undefined) delete process.env[key];
      else process.env[key] = value;
    }
    await rm(tmpDir, { recursive: true, force: true });
  });

  it("reports a clear error when open exits without output", async () => {
    await withOpenStub(`echo "Unable to block on applications (kevent)" >&2\nexit 1`);
    const { callBridge } = await import("../src/bridge.js");
    const started = Date.now();
    const result = await callBridge(["notes-folders"], { preferApp: true, timeoutMs: 10_000 });
    assert.equal(result.status, "error");
    assert.match(result.error ?? "", /exited without writing output/);
    assert.match(result.error ?? "", /kevent/);
    assert.ok(Date.now() - started < 5_000, "must not wait for the timeout");
  });

  it("waits for the app output when open -W returns early", async () => {
    // The subshell keeps the stub's command line (with the output path) while
    // it runs, like AppleBridge.app after a kevent failure of open -W.
    await withOpenStub(
      `( sleep 0.5; printf '%s' '{"status":"ok","data":{"via":"app"}}' > "$out" ) 2>/dev/null &\n` +
      `echo "Unable to block on applications (kevent)" >&2\nexit 1`
    );
    const { callBridge } = await import("../src/bridge.js");
    const result = await callBridge(["notes-folders"], { preferApp: true, timeoutMs: 10_000 });
    assert.deepEqual(result, { status: "ok", data: { via: "app" } });
  });
});
