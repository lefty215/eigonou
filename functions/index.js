import { initializeApp } from 'firebase-admin/app';
import { FieldValue, getFirestore } from 'firebase-admin/firestore';
import { onCall } from 'firebase-functions/https';
import { averages, key, validRecords } from './guide.js';

initializeApp();

/** 昇格の数え方（PracticeLevel の文数など）を変えたら版を上げ、前の集計と混ぜない。 */
const TOTALS = 'promotionTotals/v1';

/**
 * 昇格の記録を合計に足し、「次の昇格の目安」を返す。
 * 1件ずつの記録は残さない。届いた内容やエラーの詳細をログに書かないこと。
 */
export const promotionGuide = onCall({
  region: 'asia-northeast1',
  maxInstances: 2,
  memory: '256MiB',
  timeoutSeconds: 30,
  // 手元のエミュレーターでは App Check を通せない。公開した環境では必ず確かめる。
  enforceAppCheck: process.env.FUNCTIONS_EMULATOR !== 'true',
}, async (request) => {
  const document = getFirestore().doc(TOTALS);
  const records = validRecords(request.data?.records);
  if (records.length > 0) {
    await document.set(Object.fromEntries(records.map(({ mode, level, sentences }) => [key(mode, level), {
      people: FieldValue.increment(1),
      sentences: FieldValue.increment(sentences),
    }])), { merge: true });
  }
  return { averages: averages((await document.get()).data()) };
});
