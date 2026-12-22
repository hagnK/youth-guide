import { Timestamp, type Firestore } from "firebase-admin/firestore";

export class QuotaExceeded extends Error {}

/**
 * Counts one AI request against a daily limit for the user and for the app.
 * Anonymous accounts are easy to create, so the app-wide limit is what
 * actually bounds the cost. Only a uid and a count are stored, and a TTL
 * policy deletes them.
 */
export async function consumeQuota(
  db: Firestore,
  uid: string,
  today: string,
  limits: { user: number; app: number },
): Promise<void> {
  const usage = db.collection("aiUsage");
  const userRef = usage.doc(`${today}_user_${uid}`);
  const appRef = usage.doc(`${today}_app`);
  await db.runTransaction(async (transaction) => {
    const [user, app] = await transaction.getAll(userRef, appRef);
    const userCount = (user.data()?.count as number | undefined) ?? 0;
    const appCount = (app.data()?.count as number | undefined) ?? 0;
    if (userCount >= limits.user || appCount >= limits.app) {
      throw new QuotaExceeded();
    }
    const expireAt = Timestamp.fromMillis(Date.now() + 3 * 24 * 60 * 60 * 1000);
    transaction.set(userRef, { count: userCount + 1, expireAt });
    transaction.set(appRef, { count: appCount + 1, expireAt });
  });
}
