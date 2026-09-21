import { describe, expect, it } from 'vitest';
import { addDays, datesBetween, isoWeekday, localDate, monthStart, weekStart } from '../../src/domain/dates.js';
import { attributeSleepDate } from '../../src/domain/sleep.js';

describe('sanalar', () => {
  it('hafta kuni ISO tartibida', () => {
    expect(isoWeekday('2026-09-21')).toBe(1); // dushanba
    expect(isoWeekday('2026-09-27')).toBe(7); // yakshanba
  });

  it('hafta boshi dushanba', () => {
    expect(weekStart('2026-09-27')).toBe('2026-09-21');
    expect(monthStart('2026-09-27')).toBe('2026-09-01');
  });

  it('oy chegarasidan o‘tish', () => {
    expect(addDays('2026-09-30', 1)).toBe('2026-10-01');
    expect(addDays('2027-03-01', -1)).toBe('2027-02-28');
    expect(datesBetween('2026-12-30', '2027-01-02')).toEqual(['2026-12-30', '2026-12-31', '2027-01-01', '2027-01-02']);
  });

  it('vaqt mintaqasi kun chegarasini siljitadi', () => {
    // 2026-09-21T19:30Z = Toshkentda 2026-09-22 00:30
    const at = new Date('2026-09-21T19:30:00Z');
    expect(localDate(at, 'Asia/Tashkent')).toBe('2026-09-22');
    expect(localDate(at, 'UTC')).toBe('2026-09-21');
  });
});

describe('uyqu sanasi', () => {
  it('yarim tundan o‘tgan uyqu uyg‘ongan kunga tegishli', () => {
    const start = new Date('2026-09-21T18:00:00Z'); // 23:00 Toshkent
    const end = new Date('2026-09-22T01:30:00Z');   // 06:30 Toshkent
    expect(attributeSleepDate(start, end, 'Asia/Tashkent')).toBe('2026-09-22');
  });

  it('bomdoddan keyingi qo‘shimcha uyqu ham o‘sha kunga tushadi', () => {
    const start = new Date('2026-09-22T00:00:00Z'); // 05:00 Toshkent
    const end = new Date('2026-09-22T02:00:00Z');   // 07:00 Toshkent
    expect(attributeSleepDate(start, end, 'Asia/Tashkent')).toBe('2026-09-22');
  });

  it('kunduzgi uyqu boshlangan kunga tushadi', () => {
    const start = new Date('2026-09-22T09:00:00Z'); // 14:00 Toshkent
    const end = new Date('2026-09-22T09:40:00Z');   // 14:40 Toshkent
    expect(attributeSleepDate(start, end, 'Asia/Tashkent')).toBe('2026-09-22');
  });
});
