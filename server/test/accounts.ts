// Fake student addresses come from the repo's fixture file, never typed into a test.
import fixture from "../../test_env/accounts.json";

/** The n-th fixture account whose address is a student address on `campus`. */
export function student(campus: string, n = 0): string {
  const re = new RegExp(`^[fhp][0-9]{4}[0-9]+@${campus}[.]bits-pilani[.]ac[.]in$`);
  const hit = fixture.accounts.map((a) => a.email).filter((e) => re.test(e))[n];
  if (!hit) throw new Error(`no fixture student for ${campus} #${n}`);
  return hit;
}
