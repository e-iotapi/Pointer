// Who is calling: a Firebase ID token, verified, then gated to verified student addresses and OWNER_EMAILS.
import type { Env } from "./firestore";
import { verifyIdToken } from "./token";
import { CAMPUSES, isStudentEmail } from "./hub";

export interface VerifiedCaller {
  uid: string;
  email: string;
  campus: string | null; // from a student address; null for an owner without one
  isOwner: boolean;
}

export const parseOwners = (env: Env): Set<string> =>
  new Set((env.OWNER_EMAILS ?? "").split(",").map((s) => s.trim().toLowerCase()).filter(Boolean));

const CAMPUS_OF = new RegExp(`^[fhp][0-9]{4}[0-9]+@(${CAMPUSES.join("|")})[.]bits-pilani[.]ac[.]in$`);
export const campusOfEmail = (email: string): string | null => CAMPUS_OF.exec(email.toLowerCase())?.[1] ?? null;

export const canReadCampus = (caller: VerifiedCaller, campus: string): boolean => caller.isOwner || caller.campus === campus;

export async function verifyTokenCaller(token: string, env: Env): Promise<VerifiedCaller | Response> {
  let uid: string, email: string | undefined, emailVerified: boolean;
  try {
    ({ uid, email, emailVerified } = await verifyIdToken(token, env.PROJECT_ID));
  } catch {
    return new Response("unauthorized", { status: 401 });
  }
  const lower = email?.toLowerCase() ?? "";
  const isOwner = lower !== "" && parseOwners(env).has(lower);
  if (!emailVerified || !(isStudentEmail(lower) || isOwner)) return new Response("forbidden", { status: 403 });
  return { uid, email: email!, campus: campusOfEmail(lower), isOwner };
}

/** `Authorization: Bearer <idToken>` (HTTP routes). */
export async function verifyBearer(req: Request, env: Env): Promise<VerifiedCaller | Response> {
  const m = /^Bearer\s+(\S+)$/.exec(req.headers.get("Authorization") ?? "");
  if (!m) return new Response("unauthorized", { status: 401 });
  return verifyTokenCaller(m[1], env);
}

/** `Sec-WebSocket-Protocol: pointer, <idToken>` (/live). */
export async function verifyWsCaller(req: Request, env: Env): Promise<VerifiedCaller | Response> {
  const [proto, token] = (req.headers.get("Sec-WebSocket-Protocol") ?? "").split(",").map((s) => s.trim());
  if (proto !== "pointer" || !token) return new Response("unauthorized", { status: 401 });
  return verifyTokenCaller(token, env);
}
