// Pure helpers for the Railway start-up steps (no I/O, no third-party imports),
// kept apart from railway-setup.mjs so they can be unit-tested without the
// OmniRoute image.

// Keyless providers in OmniRoute 3.8.53 that call third-party services with no
// account of yours: NOAUTH_PROVIDERS in src/shared/constants/providers/noauth.ts.
export const KEYLESS_PROVIDERS = Object.freeze([
  "auggie",
  "aihorde",
  "cloudflare-playground",
  "codex-app-server",
  "devin-cli-agentic",
  "duckduckgo-web",
  "uncloseai",
  "veoaifree-web",
  "zcode",
]);

// API-key providers that fall back to an anonymous credential when you have
// not connected an account (anonymousFallback: true, plus the OpenCode
// gateways the dashboard lists under the same toggle).
export const ANONYMOUS_FALLBACK_PROVIDERS = Object.freeze([
  "kilocode",
  "opencode-go",
  "opencode-zen",
  "pollinations",
]);

const TRUE_WORDS = new Set(["1", "true", "yes", "on"]);
const FALSE_WORDS = new Set(["0", "false", "no", "off"]);

/** Parses a boolean variable; returns { value, valid } and never throws. */
export function parseBoolean(raw, fallback) {
  if (raw === undefined || raw === null || String(raw).trim() === "") {
    return { value: fallback, valid: true };
  }
  const word = String(raw).trim().toLowerCase();
  if (TRUE_WORDS.has(word)) return { value: true, valid: true };
  if (FALSE_WORDS.has(word)) return { value: false, valid: true };
  return { value: fallback, valid: false };
}

/** Returns a new array: `current` (if it is an array of strings) plus missing `required` ids. */
export function mergeProviderList(current, required) {
  const base = Array.isArray(current) ? current.filter((id) => typeof id === "string") : [];
  const known = new Set(base.map((id) => id.trim().toLowerCase()));
  const added = required.filter((id) => !known.has(id));
  return { list: [...base, ...added], added };
}

/**
 * Decides what to do with the dashboard password before OmniRoute starts.
 *   state:        "set" (the variable holds a usable password) or "locked"
 *   hasStored:    the database already holds a dashboard password
 *   markerMatches: the variable equals the value this template applied last
 * Returns { reset, writeMarker, removeMarker, message }.
 */
export function passwordPlan({ state, hasStored, markerMatches }) {
  if (state !== "set") {
    return {
      reset: false,
      writeMarker: false,
      removeMarker: true,
      message: hasStored
        ? "keeping the dashboard password stored on the volume"
        : "dashboard login locked with a random password",
    };
  }
  if (!hasStored) {
    return {
      reset: false,
      writeMarker: !markerMatches,
      removeMarker: false,
      message: "dashboard password comes from OMNIROUTE_PASSWORD (first sign-in)",
    };
  }
  if (markerMatches) {
    return {
      reset: false,
      writeMarker: false,
      removeMarker: false,
      message: "OMNIROUTE_PASSWORD unchanged; keeping the stored dashboard password",
    };
  }
  return {
    reset: true,
    writeMarker: true,
    removeMarker: false,
    message: "OMNIROUTE_PASSWORD changed; dashboard password reset to it",
  };
}
