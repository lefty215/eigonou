// 昇格の目安の計算。Firebaseに触れないので、単体で試せる。

/** これより少ない人数では平均を出さない。 */
export const MINIMUM_PEOPLE = 30;
const MODES = ['reading', 'writing'];
/** 次があるレベル（アプリの PracticeLevel.ids から最後の21を除いたもの）。 */
const LEVELS = [4, 5, 6, 7, 8, 9, 10, 11, 16];
const MAXIMUM_SENTENCES = 20000;

export const key = (mode, level) => `${mode}_${level}`;

/** 正しい形の記録だけを残す。同じ種類とレベルは1回だけ数える。 */
export function validRecords(records) {
  if (!Array.isArray(records) || records.length > MODES.length * LEVELS.length) return [];
  const found = new Map();
  for (const record of records) {
    const { mode, level, sentences } = record ?? {};
    if (!MODES.includes(mode) || !LEVELS.includes(level)) continue;
    if (!Number.isInteger(sentences) || sentences < 1 || sentences > MAXIMUM_SENTENCES) continue;
    if (!found.has(key(mode, level))) found.set(key(mode, level), { mode, level, sentences });
  }
  return [...found.values()];
}

/** 人数が集まったレベルの平均だけを返す。人数や合計は返さない。 */
export function averages(totals = {}) {
  const result = Object.fromEntries(MODES.map((mode) => [mode, {}]));
  for (const mode of MODES) {
    for (const level of LEVELS) {
      const total = totals[key(mode, level)];
      if (total?.people >= MINIMUM_PEOPLE) result[mode][level] = Math.round(total.sentences / total.people);
    }
  }
  return result;
}
