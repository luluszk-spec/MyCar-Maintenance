/**
 * Runs the web app's reminder logic over fixed inputs and stores the results,
 * so the Swift port can be tested against them.
 *
 *   TZ=UTC npx tsx ios/scripts/generate-parity-fixture.ts
 *
 * TZ=UTC matches the production server, where month arithmetic runs in UTC.
 */
import { writeFileSync } from "node:fs";
import path from "node:path";
import type { MaintenanceRecord, MaintenanceType, Vehicle } from "@prisma/client";
import { computeMaintenanceStatuses, formatRemaining, isUrgent } from "../../src/lib/maintenance";

if (new Date(2026, 0, 1).getTime() !== Date.UTC(2026, 0, 1)) throw new Error("Run with TZ=UTC");

type TypeInput = {
  id: string;
  vehicleType: string | null;
  km: number | null;
  months: number | null;
  isCheckOnly: boolean;
};
type RecordInput = { typeId: string | null; date: string; odometer: number };
type Case = {
  name: string;
  now: string;
  vehicleType: string;
  currentOdometer: number;
  types: TypeInput[];
  records: RecordInput[];
};

const type = (id: string, over: Partial<TypeInput> = {}): TypeInput => ({
  id,
  vehicleType: "CAR",
  km: null,
  months: null,
  isCheckOnly: false,
  ...over,
});
const rec = (typeId: string | null, day: string, odometer: number): RecordInput => ({
  typeId,
  date: `${day}T00:00:00.000Z`,
  odometer,
});
const base = { now: "2026-12-09T03:00:00.000Z", vehicleType: "CAR", currentOdometer: 12345 };

const cases: Case[] = [
  {
    ...base,
    name: "km and months, sorted by urgency",
    types: [
      type("tire", { km: 30000, months: 60 }),
      type("oil", { km: 5000, months: 6 }),
      type("brake", { km: 20000 }),
      type("inspection", { months: 24 }),
    ],
    records: [
      rec("tire", "2024-05-01", 5000),
      rec("oil", "2026-08-01", 10000),
      rec("oil", "2026-01-01", 5000),
      rec("brake", "2025-01-01", 3000),
      rec("inspection", "2025-01-05", 4000),
    ],
  },
  {
    ...base,
    name: "month end overflow",
    types: [
      type("a", { months: 1 }),
      type("b", { months: 6 }),
      type("c", { months: 12 }),
      type("d", { months: 3 }),
    ],
    records: [
      rec("a", "2026-01-31", 1),
      rec("b", "2026-08-31", 1),
      rec("c", "2024-02-29", 1),
      rec("d", "2026-11-30", 1),
    ],
  },
  {
    ...base,
    name: "due exactly now and at the boundary",
    now: "2026-12-09T00:00:00.000Z",
    types: [
      type("today", { months: 1 }),
      type("tomorrow", { months: 1 }),
      type("km-zero", { km: 2345 }),
      type("km-600", { km: 2945 }),
      type("km-601", { km: 2946 }),
    ],
    records: [
      rec("today", "2026-11-09", 1),
      rec("tomorrow", "2026-11-10", 1),
      rec("km-zero", "2026-11-10", 10000),
      rec("km-600", "2026-11-10", 10000),
      rec("km-601", "2026-11-10", 10000),
    ],
  },
  {
    ...base,
    name: "check-only types appear only once due",
    types: [
      type("due", { months: 6, isCheckOnly: true }),
      type("not-due", { months: 12, isCheckOnly: true }),
      type("no-period", { km: 100, isCheckOnly: true }),
    ],
    records: [
      rec("due", "2026-03-01", 9000),
      rec("due", "2025-09-01", 8000),
      rec("not-due", "2026-03-01", 9000),
      rec("no-period", "2026-03-01", 9000),
    ],
  },
  {
    ...base,
    name: "vehicle type filter, no interval, no record, free text",
    vehicleType: "MOTORCYCLE",
    types: [
      type("car-only", { km: 1000 }),
      type("shared", { vehicleType: null, km: 5000 }),
      type("moto", { vehicleType: "MOTORCYCLE", km: 400 }),
      type("no-interval", { vehicleType: null }),
      type("no-record", { vehicleType: null, km: 1000 }),
    ],
    records: [
      rec("car-only", "2026-01-01", 1),
      rec("shared", "2026-01-01", 10000),
      rec("moto", "2026-01-01", 10000),
      rec("no-interval", "2026-01-01", 1),
      rec(null, "2026-01-01", 1),
    ],
  },
];

const RealDate = Date;
function at<T>(now: string, run: () => T): T {
  const fixed = new RealDate(now).getTime();
  globalThis.Date = class extends RealDate {
    constructor(...args: unknown[]) {
      if (args.length === 0) super(fixed);
      else super(...(args as [number]));
    }
  } as DateConstructor;
  try {
    return run();
  } finally {
    globalThis.Date = RealDate;
  }
}

const output = cases.map((c) => {
  const vehicle = { type: c.vehicleType, currentOdometer: c.currentOdometer } as Vehicle;
  const types = c.types.map((t) => ({
    id: t.id,
    name: t.id,
    vehicleType: t.vehicleType,
    defaultIntervalKm: t.km,
    defaultIntervalMonths: t.months,
    isCheckOnly: t.isCheckOnly,
  })) as MaintenanceType[];
  const records = c.records.map((r, i) => ({
    id: String(i),
    maintenanceTypeId: r.typeId,
    date: new RealDate(r.date),
    odometer: r.odometer,
    cost: null,
    memo: null,
  })) as MaintenanceRecord[];
  const statuses = at(c.now, () => computeMaintenanceStatuses(vehicle, types, records));
  return {
    ...c,
    expected: statuses.map((s) => ({
      typeId: s.maintenanceTypeId,
      dueByKm: s.dueByKm,
      dueByDate: s.dueByDate?.toISOString() ?? null,
      remainingKm: s.remainingKm,
      remainingDays: s.remainingDays,
      isOverdue: s.isOverdue,
      urgencyScore: s.urgencyScore,
      isCheckOnly: s.isCheckOnly,
      historyCount: s.history.length,
      isUrgent: isUrgent(s),
      text: formatRemaining(s),
    })),
  };
});

const out = path.resolve(import.meta.dirname, "../MyCarTests/Fixtures/reminder-parity.json");
writeFileSync(out, JSON.stringify(output, null, 2) + "\n");
console.log(output.map((c) => `${c.name}: ${c.expected.map((e) => `${e.typeId} ${e.text}`).join(", ")}`).join("\n"));
