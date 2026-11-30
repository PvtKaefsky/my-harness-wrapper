export const REACTION_DELAY_MS = 1500;

export function onPress(handler) {
  setTimeout(handler, REACTION_DELAY_MS);
}
