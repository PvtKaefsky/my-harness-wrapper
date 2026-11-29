import test from "node:test";
import assert from "node:assert/strict";
import { onPress } from "../src/button.js";

test("onPress calls the handler", async () => {
  await new Promise((resolve) => onPress(resolve));
  assert.ok(true);
});
