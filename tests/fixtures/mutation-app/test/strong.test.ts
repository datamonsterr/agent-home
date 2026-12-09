import { expect, test } from 'vitest';
import { applyDiscount } from '../src/price';

test('rounds the discounted price to the nearest cent', () => {
  expect(applyDiscount(199, 25)).toBe(149);
  expect(applyDiscount(103, 50)).toBe(52);
});

test('clamps the discount to the interval from zero to one hundred percent', () => {
  expect(applyDiscount(199, -10)).toBe(199);
  expect(applyDiscount(199, 110)).toBe(0);
});
