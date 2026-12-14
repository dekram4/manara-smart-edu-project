import { HierarchicalConfig } from '../types';
import { dedupeHierarchicalConfigs } from './academic';
import { getRecordTeacherId, normalizeScopeValue } from './scope';

/**
 * نسخُ إعداد معلمٍ إلى معلمٍ آخر: الشجرة الأكاديمية، ومعها — إن طُلب —
 * المحتوى المربوط بها (محتوى الدروس والاختبارات).
 *
 * ── لماذا تُعاد كتابة كل حقول المالك ──
 * المالك يُقرأ من `teacher_id ?? teacherId ?? createdBy`. وكان النسخ يغيّر
 * `createdBy` وحده، فبقي `teacher_id` يدلّ على المعلم المصدر: النسخةُ
 * تُحسب له، ويدمجها `dedupeHierarchicalConfigs` في شجرته هو، فلا يصل إلى
 * المعلم المستهدف شيء — «الدمج ما صار شي» — و«الاستبدال» يحذف شجرته
 * ولا يضع مكانها شيئاً.
 */

export type CopyTarget = { id: string; name: string };

type Owned = Record<string, unknown>;

/** يكتب المعلم المستهدف في كل حقول المالك. */
export function stampOwner<T extends Owned>(record: T, target: CopyTarget): T {
  return {
    ...record,
    teacher_id: target.id,
    teacherId: target.id,
    createdBy: target.id,
    createdByName: target.name,
  };
}

const deepClone = <T,>(value: T): T => JSON.parse(JSON.stringify(value));

/**
 * الشجرة بعد النسخ.
 *
 * [mode] `merge`: تبقى شجرة المستهدف وتُضاف إليها شجرة المصدر، والصفّ
 * المكرّر يتّحد بمواده وفصوله ووحداته ودروسه. `replace`: تُحذف شجرة
 * المستهدف وحده وتحلّ محلّها. وما يملكه غيرهما — والمصدرُ منهم — لا يُمسّ.
 */
export function copyAcademicTree(
  all: HierarchicalConfig[],
  sourceId: string,
  target: CopyTarget,
  mode: 'merge' | 'replace',
  copiedFromName = '',
): { next: HierarchicalConfig[]; copied: HierarchicalConfig[] } {
  const source = normalizeScopeValue(sourceId);
  const targetKey = normalizeScopeValue(target.id);
  const owner = (config: HierarchicalConfig) => getRecordTeacherId(config as unknown as Owned);

  const copied = all
    .filter(config => owner(config) === source)
    .map(config => ({
      ...stampOwner(deepClone(config) as unknown as Owned, target),
      createdByAdmin: true,
      copiedFrom: sourceId,
      copiedFromName,
      createdAt: new Date().toISOString(),
    }) as unknown as HierarchicalConfig);

  const others = all.filter(config => owner(config) !== targetKey);
  const targetExisting = mode === 'merge' ? all.filter(config => owner(config) === targetKey) : [];
  return {
    next: dedupeHierarchicalConfigs([...others, ...targetExisting, ...copied]),
    copied,
  };
}

/** مسار السجلّ في الشجرة: صفّ، مادة، فصل، وحدة، درس. */
const pathKey = (record: Owned) =>
  ['grade', 'subject', 'term', 'unit', 'lesson']
    .map(field => normalizeScopeValue(record[field]))
    .join('\u0000');

/**
 * يكرّر سجلّات المعلم المصدر — محتوى دروس أو اختبارات — للمعلم المستهدف.
 *
 * يُنسخ ما يقع في صفوف الشجرة المنسوخة وحدها. ولكل نسخة معرّفٌ جديد، فالأصل
 * يبقى للمصدر كما هو. وما عند المستهدف في المسار نفسه لا يتكرّر:
 * محتوى الدرس يُعرف بمساره، والاختبار بمساره وعنوانه.
 */
export function copyOwnedRecords<T extends Owned>(
  records: T[],
  sourceId: string,
  target: CopyTarget,
  grades: string[],
  kind: 'lesson' | 'quiz',
): T[] {
  const source = normalizeScopeValue(sourceId);
  const targetKey = normalizeScopeValue(target.id);
  const wantedGrades = new Set(grades.map(normalizeScopeValue));
  const live = records.filter(record => record && !record.deleted);
  const identity = (record: Owned) =>
    kind === 'quiz'
      ? `${pathKey(record)}\u0000${normalizeScopeValue(record.title)}\u0000${normalizeScopeValue(record.quizType)}`
      : pathKey(record);

  const taken = new Set(
    live.filter(record => getRecordTeacherId(record) === targetKey).map(identity),
  );
  const stamp = Date.now();
  const out: T[] = [];
  live
    .filter(record => getRecordTeacherId(record) === source)
    .filter(record => wantedGrades.has(normalizeScopeValue(record.grade)))
    .forEach((record, index) => {
      const key = identity(record);
      if (taken.has(key)) return;
      taken.add(key);
      const now = new Date().toISOString();
      out.push({
        ...stampOwner(deepClone(record), target),
        id: `${kind}_${stamp}_${index}_${Math.random().toString(36).slice(2, 7)}`,
        copiedFrom: record.id,
        createdAt: now,
        lastModified: now,
      } as T);
    });
  return out;
}
