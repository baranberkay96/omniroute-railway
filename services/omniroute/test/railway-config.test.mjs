// Unit tests for the pure start-up helpers: node --test test/*.test.mjs
import assert from "node:assert/strict";
import { test } from "node:test";
import {
  ANONYMOUS_FALLBACK_PROVIDERS,
  KEYLESS_PROVIDERS,
  mergeProviderList,
  parseBoolean,
  passwordPlan,
} from "../railway-config.mjs";

test("parseBoolean accepts common words and falls back on anything else", () => {
  assert.deepEqual(parseBoolean(undefined, true), { value: true, valid: true });
  assert.deepEqual(parseBoolean("", false), { value: false, valid: true });
  assert.deepEqual(parseBoolean(" FALSE ", true), { value: false, valid: true });
  assert.deepEqual(parseBoolean("yes", false), { value: true, valid: true });
  assert.deepEqual(parseBoolean("0", true), { value: false, valid: true });
  assert.deepEqual(parseBoolean("maybe", true), { value: true, valid: false });
});

test("mergeProviderList keeps existing entries and adds only missing ids", () => {
  const current = ["openai-custom", "DuckDuckGo-Web"];
  const { list, added } = mergeProviderList(current, ["duckduckgo-web", "aihorde"]);
  assert.deepEqual(list, ["openai-custom", "DuckDuckGo-Web", "aihorde"]);
  assert.deepEqual(added, ["aihorde"]);
  assert.deepEqual(current, ["openai-custom", "DuckDuckGo-Web"], "input is not mutated");
});

test("mergeProviderList tolerates missing or malformed settings", () => {
  assert.deepEqual(mergeProviderList(undefined, ["a"]).list, ["a"]);
  assert.deepEqual(mergeProviderList("a,b", ["a"]).list, ["a"]);
  assert.deepEqual(mergeProviderList([1, null, "b"], ["a"]).list, ["b", "a"]);
});

test("provider lists are lower-case ids without duplicates", () => {
  for (const list of [KEYLESS_PROVIDERS, ANONYMOUS_FALLBACK_PROVIDERS]) {
    assert.equal(new Set(list).size, list.length);
    for (const id of list) assert.match(id, /^[a-z0-9-]+$/);
  }
});

test("passwordPlan: a locked password never resets and forgets the marker", () => {
  for (const hasStored of [true, false]) {
    const plan = passwordPlan({ state: "locked", hasStored, markerMatches: false });
    assert.equal(plan.reset, false);
    assert.equal(plan.writeMarker, false);
    assert.equal(plan.removeMarker, true);
  }
});

test("passwordPlan: first start records the variable without touching the database", () => {
  const plan = passwordPlan({ state: "set", hasStored: false, markerMatches: false });
  assert.deepEqual([plan.reset, plan.writeMarker, plan.removeMarker], [false, true, false]);
});

test("passwordPlan: an unchanged variable keeps a password changed in the dashboard", () => {
  const plan = passwordPlan({ state: "set", hasStored: true, markerMatches: true });
  assert.deepEqual([plan.reset, plan.writeMarker, plan.removeMarker], [false, false, false]);
});

test("passwordPlan: a changed variable resets the stored password", () => {
  const plan = passwordPlan({ state: "set", hasStored: true, markerMatches: false });
  assert.deepEqual([plan.reset, plan.writeMarker, plan.removeMarker], [true, true, false]);
});

test("passwordPlan treats unknown states as locked", () => {
  const plan = passwordPlan({ state: "weird", hasStored: true, markerMatches: true });
  assert.equal(plan.reset, false);
  assert.equal(plan.removeMarker, true);
});
