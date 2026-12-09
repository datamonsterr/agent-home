import { expect, test } from 'vitest';
import { applyDiscount } from '../src/price';

test('returns a number', () => {
  expect(typeof applyDiscount(199, 25)).toBe('number');
});
