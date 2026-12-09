export function applyDiscount(cents: number, percent: number): number {
  const discount = Math.max(0, Math.min(percent, 100));
  return Math.round(cents * (100 - discount) / 100);
}
