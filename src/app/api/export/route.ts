import { NextResponse } from "next/server";
import { prisma } from "@/lib/prisma";
import { getCurrentUserId } from "@/lib/session";

/**
 * Full export of the signed-in user's data, consumed by the iOS app's importer.
 * Bump formatVersion when the shape changes in a way the importer must know about.
 */
export async function GET() {
  const userId = await getCurrentUserId();
  if (!userId) return NextResponse.json({ error: "unauthorized" }, { status: 401 });

  // A single transaction keeps `summary` and cross-references consistent.
  const [user, maintenanceTypes, vehicles, records] = await prisma.$transaction([
    prisma.user.findUnique({
      where: { id: userId },
      select: { email: true, name: true },
    }),
    prisma.maintenanceType.findMany({
      where: { userId },
      omit: { userId: true },
      orderBy: { createdAt: "asc" },
    }),
    prisma.vehicle.findMany({
      where: { userId },
      omit: { userId: true },
      orderBy: { createdAt: "asc" },
    }),
    prisma.maintenanceRecord.findMany({
      where: { vehicle: { userId } },
      orderBy: { date: "asc" },
    }),
  ]);
  if (!user) return NextResponse.json({ error: "unauthorized" }, { status: 401 });

  const now = new Date();
  // sv-SE formats as YYYY-MM-DD; use the users' timezone rather than the server's.
  const stamp = now.toLocaleDateString("sv-SE", { timeZone: "Asia/Tokyo" }).replaceAll("-", "");

  return NextResponse.json(
    {
      formatVersion: 1,
      exportedAt: now,
      user,
      maintenanceTypes,
      vehicles,
      records,
      summary: {
        vehicleCount: vehicles.length,
        maintenanceTypeCount: maintenanceTypes.length,
        recordCount: records.length,
        totalCost: records.reduce((sum, r) => sum + (r.cost ?? 0), 0),
      },
    },
    {
      headers: {
        "Content-Disposition": `attachment; filename="mycar-export-${stamp}.json"`,
        "Cache-Control": "no-store",
      },
    }
  );
}
