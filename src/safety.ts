import { bridgeData, type BridgeOptions } from "./bridge.js";

export interface OperationProfile {
  name: string;
  lane: string;
  timeoutMs: number;
  queueTimeoutMs: number;
  maxOutputBytes?: number;
  preferApp?: boolean;
}

interface Waiter {
  profile: OperationProfile;
  timer: NodeJS.Timeout;
  resolve: () => void;
  reject: (err: Error) => void;
}

interface LaneState {
  running: boolean;
  queue: Waiter[];
}

const DEFAULT_OUTPUT_BYTES = 2 * 1024 * 1024;
const LARGE_OUTPUT_BYTES = 8 * 1024 * 1024;
const BRIDGE_TIMEOUT_ATTEMPTS = 2;

const laneStates = new Map<string, LaneState>();

// Reason: profiles whose commands run osascript send AppleEvents. macOS binds
// the Automation grant to the responsible process, so these run through
// AppleBridge.app ("Orchard") instead of inheriting node/claude (#27).
const APPLE_EVENTS_VIA_APP = true;

export const OPERATION_PROFILES = {
  calendarRead: {
    name: "calendar.read",
    lane: "calendar",
    timeoutMs: 15_000,
    queueTimeoutMs: 1_000,
    maxOutputBytes: DEFAULT_OUTPUT_BYTES,
  },
  calendarWrite: {
    name: "calendar.write",
    lane: "calendar",
    timeoutMs: 20_000,
    queueTimeoutMs: 1_000,
    maxOutputBytes: DEFAULT_OUTPUT_BYTES,
  },
  messagesRead: {
    // Reason: chat.db needs Full Disk Access, granted to AppleBridge.app only.
    name: "messages.read",
    lane: "messages",
    timeoutMs: 20_000,
    queueTimeoutMs: 1_000,
    maxOutputBytes: DEFAULT_OUTPUT_BYTES,
    preferApp: true,
  },
  messagesSearch: {
    name: "messages.search",
    lane: "messages",
    timeoutMs: 30_000,
    queueTimeoutMs: 1_000,
    maxOutputBytes: DEFAULT_OUTPUT_BYTES,
    preferApp: true,
  },
  contactsRead: {
    name: "contacts.read",
    lane: "contacts",
    timeoutMs: 15_000,
    queueTimeoutMs: 1_000,
    maxOutputBytes: DEFAULT_OUTPUT_BYTES,
  },
  contactsWrite: {
    name: "contacts.write",
    lane: "contacts",
    // Reason: normalize_phones may scan and save every contact in one call.
    timeoutMs: 60_000,
    queueTimeoutMs: 1_000,
    maxOutputBytes: LARGE_OUTPUT_BYTES,
    preferApp: APPLE_EVENTS_VIA_APP,
  },
  fileRead: {
    name: "files.read",
    lane: "files",
    timeoutMs: 20_000,
    queueTimeoutMs: 500,
    maxOutputBytes: LARGE_OUTPUT_BYTES,
  },
  fileWrite: {
    name: "files.write",
    lane: "files",
    timeoutMs: 30_000,
    queueTimeoutMs: 500,
    maxOutputBytes: DEFAULT_OUTPUT_BYTES,
  },
  keynote: {
    name: "keynote.apple-events",
    lane: "keynote",
    timeoutMs: 30_000,
    queueTimeoutMs: 1_000,
    maxOutputBytes: LARGE_OUTPUT_BYTES,
    preferApp: APPLE_EVENTS_VIA_APP,
  },
  mailMetadata: {
    name: "mail.metadata",
    lane: "mail",
    timeoutMs: 15_000,
    queueTimeoutMs: 500,
    maxOutputBytes: DEFAULT_OUTPUT_BYTES,
    preferApp: APPLE_EVENTS_VIA_APP,
  },
  mailScan: {
    name: "mail.scan",
    lane: "mail",
    timeoutMs: 30_000,
    queueTimeoutMs: 500,
    maxOutputBytes: DEFAULT_OUTPUT_BYTES,
    preferApp: APPLE_EVENTS_VIA_APP,
  },
  mailExport: {
    // Reason: reads the full message source and may render it with WebKit.
    name: "mail.export",
    lane: "mail",
    timeoutMs: 45_000,
    queueTimeoutMs: 500,
    maxOutputBytes: DEFAULT_OUTPUT_BYTES,
    preferApp: APPLE_EVENTS_VIA_APP,
  },
  mailExportBatch: {
    // Reason: one source read and one WebKit render per message, up to
    // MAIL_EXPORT_MAX_IDS (20) messages merged into one PDF.
    name: "mail.export_batch",
    lane: "mail",
    timeoutMs: 240_000,
    queueTimeoutMs: 500,
    maxOutputBytes: DEFAULT_OUTPUT_BYTES,
    preferApp: APPLE_EVENTS_VIA_APP,
  },
  mailWrite: {
    name: "mail.write",
    lane: "mail",
    timeoutMs: 20_000,
    queueTimeoutMs: 500,
    maxOutputBytes: DEFAULT_OUTPUT_BYTES,
    preferApp: APPLE_EVENTS_VIA_APP,
  },
  mailStatus: {
    // Reason: one whose-lookup per message in a single mailbox; a batch of
    // MAIL_BATCH_MAX_IDS needs more than a single write but stays bounded.
    name: "mail.status",
    lane: "mail",
    timeoutMs: 60_000,
    queueTimeoutMs: 500,
    maxOutputBytes: DEFAULT_OUTPUT_BYTES,
    preferApp: APPLE_EVENTS_VIA_APP,
  },
  mailMove: {
    // Reason: one whose-lookup per message in the source mailbox; a batch of
    // MAIL_BATCH_MAX_IDS needs more than a single write but stays bounded.
    name: "mail.move",
    lane: "mail",
    timeoutMs: 60_000,
    queueTimeoutMs: 500,
    maxOutputBytes: DEFAULT_OUTPUT_BYTES,
    preferApp: APPLE_EVENTS_VIA_APP,
  },
  notes: {
    name: "notes.apple-events",
    lane: "notes",
    timeoutMs: 20_000,
    queueTimeoutMs: 1_000,
    maxOutputBytes: DEFAULT_OUTPUT_BYTES,
    preferApp: APPLE_EVENTS_VIA_APP,
  },
  numbers: {
    name: "numbers.apple-events",
    lane: "numbers",
    timeoutMs: 30_000,
    queueTimeoutMs: 1_000,
    maxOutputBytes: LARGE_OUTPUT_BYTES,
    preferApp: APPLE_EVENTS_VIA_APP,
  },
  pages: {
    name: "pages.apple-events",
    lane: "pages",
    timeoutMs: 30_000,
    queueTimeoutMs: 1_000,
    maxOutputBytes: LARGE_OUTPUT_BYTES,
    preferApp: APPLE_EVENTS_VIA_APP,
  },
  remindersRead: {
    name: "reminders.read",
    lane: "reminders",
    timeoutMs: 15_000,
    queueTimeoutMs: 1_000,
    maxOutputBytes: DEFAULT_OUTPUT_BYTES,
  },
  remindersWrite: {
    name: "reminders.write",
    lane: "reminders",
    timeoutMs: 20_000,
    queueTimeoutMs: 1_000,
    maxOutputBytes: DEFAULT_OUTPUT_BYTES,
  },
  systemDoctor: {
    name: "system.doctor",
    lane: "doctor",
    // Reason: up to three permission prompts (8 s each, PermissionGate) plus
    // five 5 s app probes must fit; the doctor runs rarely.
    timeoutMs: 45_000,
    queueTimeoutMs: 500,
    maxOutputBytes: DEFAULT_OUTPUT_BYTES,
    // Reason: TCC grants belong to AppleBridge.app; the bare binary reports
    // Calendar/Contacts as denied even when every tool works.
    preferApp: true,
  },
  // Linux: calls go over the network to iCloud through icloud-mcp, so the
  // budgets are larger than for local EventKit, but each call stays bounded.
  icloudCalendarRead: {
    name: "icloud.calendar.read",
    lane: "calendar",
    timeoutMs: 30_000,
    queueTimeoutMs: 1_000,
    maxOutputBytes: DEFAULT_OUTPUT_BYTES,
  },
  icloudCalendarWrite: {
    name: "icloud.calendar.write",
    lane: "calendar",
    timeoutMs: 45_000,
    queueTimeoutMs: 1_000,
    maxOutputBytes: DEFAULT_OUTPUT_BYTES,
  },
  icloudContactsRead: {
    name: "icloud.contacts.read",
    lane: "contacts",
    timeoutMs: 30_000,
    queueTimeoutMs: 1_000,
    maxOutputBytes: DEFAULT_OUTPUT_BYTES,
  },
  icloudContactsWrite: {
    // Reason: normalize_phones scans the address book and then saves a few
    // vCards; icloud-mcp's own write rate limit keeps the saves per call low.
    name: "icloud.contacts.write",
    lane: "contacts",
    timeoutMs: 45_000,
    queueTimeoutMs: 1_000,
    maxOutputBytes: DEFAULT_OUTPUT_BYTES,
  },
  icloudMailRead: {
    name: "icloud.mail.read",
    lane: "mail",
    timeoutMs: 30_000,
    queueTimeoutMs: 500,
    maxOutputBytes: DEFAULT_OUTPUT_BYTES,
  },
  icloudMailWrite: {
    // Reason: a batch of MAIL_BATCH_MAX_IDS flag changes needs one read and
    // one STORE per message over IMAP.
    name: "icloud.mail.write",
    lane: "mail",
    timeoutMs: 60_000,
    queueTimeoutMs: 500,
    maxOutputBytes: DEFAULT_OUTPUT_BYTES,
  },
  icloudSystem: {
    name: "icloud.system",
    lane: "doctor",
    timeoutMs: 45_000,
    queueTimeoutMs: 500,
    maxOutputBytes: DEFAULT_OUTPUT_BYTES,
  },
} satisfies Record<string, OperationProfile>;

export async function safeBridgeData(
  args: string[],
  profile: OperationProfile
): Promise<unknown> {
  const options: BridgeOptions = {
    timeoutMs: profile.timeoutMs,
    maxOutputBytes: profile.maxOutputBytes,
    preferApp: profile.preferApp,
  };
  return runWithOperationProfile(
    {
      ...profile,
      // callBridge() may spend one full timeout on the direct process and then
      // retry the same request through the .app bundle for TCC-gated services.
      timeoutMs: profile.timeoutMs * BRIDGE_TIMEOUT_ATTEMPTS,
    },
    () => bridgeData(args, options)
  );
}

export async function runWithOperationProfile<T>(
  profile: OperationProfile,
  operation: () => Promise<T>
): Promise<T> {
  const release = await acquireLane(profile);
  let timeout: NodeJS.Timeout | undefined;

  const operationPromise = Promise.resolve()
    .then(operation)
    .finally(() => {
      if (timeout) clearTimeout(timeout);
      release();
    });

  operationPromise.catch(() => {
    // The caller observes this rejection through the race below unless the
    // timeout has already fired. Either way, avoid an unhandled rejection when
    // the underlying work finishes after a timeout response was returned.
  });

  const timeoutPromise = new Promise<never>((_, reject) => {
    timeout = setTimeout(() => {
      reject(
        new Error(
          `${profile.name} exceeded ${profile.timeoutMs}ms safety budget`
        )
      );
    }, profile.timeoutMs);
    timeout.unref();
  });

  return Promise.race([operationPromise, timeoutPromise]);
}

function acquireLane(profile: OperationProfile): Promise<() => void> {
  const state = laneStates.get(profile.lane) ?? { running: false, queue: [] };
  laneStates.set(profile.lane, state);

  if (!state.running) {
    state.running = true;
    return Promise.resolve(() => releaseLane(profile.lane));
  }

  return new Promise((resolve, reject) => {
    const waiter: Waiter = {
      profile,
      timer: setTimeout(() => {
        const idx = state.queue.indexOf(waiter);
        if (idx >= 0) state.queue.splice(idx, 1);
        reject(
          new Error(
            `${profile.lane} is busy with another orchard-mcp operation; retry after the current call finishes.`
          )
        );
      }, profile.queueTimeoutMs),
      resolve: () => {
        clearTimeout(waiter.timer);
        resolve(() => releaseLane(profile.lane));
      },
      reject,
    };
    waiter.timer.unref();
    state.queue.push(waiter);
  });
}

function releaseLane(lane: string): void {
  const state = laneStates.get(lane);
  if (!state) return;

  const next = state.queue.shift();
  if (next) {
    next.resolve();
    return;
  }

  state.running = false;
}
