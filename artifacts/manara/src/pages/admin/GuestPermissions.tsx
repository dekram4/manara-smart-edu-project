import React, { useCallback, useEffect, useState } from 'react';
import { managementRequest } from '../../utils/managementApi';

/**
 * صلاحيات الزائر: ما يُفتح لمن يضغط «جرّب التطبيق كزائر» داخل كل بطاقة.
 *
 * كانت أرقاماً ثابتةً في التطبيق لا يغيّرها إلا إصدارٌ جديد. صارت تُحفظ في
 * الخادم (`/api/demo-rules`) ويقرؤها التطبيقُ عند دخول الزائر. والزائرُ الذي
 * دخل قبل الحفظ يأخذ الجديدَ في دخوله التالي.
 */

type LimitField = { key: string; label: string };
type DemoRules = Record<string, number | boolean | string | string[]> & {
  studyGames: string[];
  allSurahs: boolean;
  teaserCards: string[];
  hiddenCards: string[];
  updatedAt: string;
};
interface DemoRulesResponse {
  rules: DemoRules;
  isDefault: boolean;
  schema: {
    limits: LimitField[];
    max: number;
    studyGames: string[];
    teaserCards: string[];
    hiddenCards?: string[];
    defaults: DemoRules;
  };
}

const STUDY_GAME_LABELS: Record<string, string> = {
  balloons: 'البالونات',
  fishing: 'الصيد',
  train: 'القطار',
  slingshot: 'المقلاع',
  basket: 'السلة',
};

const CARD_LABELS: Record<string, string> = {
  lesson: 'شرح الدرس',
  cinema: 'سينما منارة',
  games: 'عالم الترفيه',
  personality: 'شخصيتي',
  tutor: 'المعلم الافتراضي',
  quiz: 'مركز الاختبارات',
  solver: 'حلّ المسائل',
  meeting: 'اللقاء المباشر',
  chat: 'دردشة منارة',
  challenge: 'تحدَّ زملاءك',
  study: 'مغامرة الأذكياء ومهمة المذاكرة',
  recite: 'أبطال تسميع القرآن (الروضة)',
  write: 'قلمي السحري (الروضة)',
  kgworld: 'عالم الحكايات والمغامرات (الروضة)',
};

const toggle = (list: string[], value: string) =>
  list.includes(value) ? list.filter(item => item !== value) : [...list, value];

const GuestPermissions: React.FC = () => {
  const [data, setData] = useState<DemoRulesResponse | null>(null);
  const [draft, setDraft] = useState<DemoRules | null>(null);
  const [loading, setLoading] = useState(false);
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState('');
  const [notice, setNotice] = useState('');

  const load = useCallback(async () => {
    setLoading(true);
    setError('');
    try {
      const response = await managementRequest<DemoRulesResponse>('/api/demo-rules');
      setData(response);
      setDraft({ ...response.rules, hiddenCards: response.rules.hiddenCards ?? [] });
    } catch (err) {
      setError(err instanceof Error ? err.message : 'تعذر تحميل صلاحيات الزائر');
    } finally {
      setLoading(false);
    }
  }, []);

  useEffect(() => { void load(); }, [load]);

  const save = async (rules: DemoRules) => {
    setSaving(true);
    setError('');
    setNotice('');
    try {
      const response = await managementRequest<DemoRulesResponse>('/api/demo-rules', {
        method: 'PUT',
        body: JSON.stringify(rules),
      });
      setData(response);
      setDraft(response.rules);
      setNotice('تم الحفظ. يطبَّق على الزائر من دخوله التالي للتطبيق.');
    } catch (err) {
      setError(err instanceof Error ? err.message : 'تعذر الحفظ');
    } finally {
      setSaving(false);
    }
  };

  const max = data?.schema.max ?? 999;
  const setLimit = (key: string, raw: string) => {
    const n = Math.max(0, Math.min(max, Math.floor(Number(raw) || 0)));
    setDraft(current => (current ? { ...current, [key]: n } : current));
  };

  return (
    <div className="dashboard-page dashboard-consistent-page animate-fadeIn" dir="rtl">
      <div className="dashboard-section-header">
        <div>
          <h2 className="text-4xl font-black text-indigo-800">صلاحيات الزائر</h2>
          <p className="mt-1 font-medium text-indigo-500">
            حدّد ما يُفتح لمن يدخل التطبيق بزر «جرّب التطبيق كزائر» بدون حساب.
          </p>
        </div>
        <button
          onClick={() => void load()}
          className="rounded-2xl bg-white px-5 py-3 font-black text-indigo-700 shadow hover:bg-indigo-50"
        >
          تحديث
        </button>
      </div>

      {error && (
        <div className="whitespace-pre-line rounded-2xl border-2 border-red-200 bg-red-50 p-4 font-bold text-red-700">{error}</div>
      )}
      {loading && !data && <div className="p-10 text-center font-black text-indigo-700">جارٍ التحميل…</div>}

      {data && draft && (
        <div className="dashboard-surface space-y-6 border-indigo-200">
          <p className="rounded-xl bg-amber-50 p-3 text-sm font-bold text-amber-800">
            {data.isDefault
              ? 'تُطبَّق الآن الإعدادات الافتراضية.'
              : `آخر حفظ: ${draft.updatedAt ? new Date(draft.updatedAt).toLocaleString('ar') : '—'}`}
            {' '}الرقم 0 يقفل الميزة كلها، ورقم كبير (مثل {max}) يفتحها كلها.
          </p>

          <section className="space-y-3">
            <h3 className="text-xl font-black text-indigo-900">الأعداد المفتوحة داخل البطاقات</h3>
            <div className="grid grid-cols-1 gap-3 md:grid-cols-2">
              {data.schema.limits.map(field => (
                <label key={field.key} className="flex items-center gap-3 rounded-2xl border-2 border-indigo-100 bg-indigo-50 p-3">
                  <span className="flex-1 text-sm font-black text-indigo-900">{field.label}</span>
                  <input
                    type="number"
                    min={0}
                    max={max}
                    value={Number(draft[field.key] ?? 0)}
                    onChange={e => setLimit(field.key, e.target.value)}
                    className="w-24 rounded-xl border-2 border-indigo-200 bg-white p-2 text-center font-black"
                  />
                </label>
              ))}
            </div>
          </section>

          <section className="space-y-3">
            <h3 className="text-xl font-black text-indigo-900">ألعاب المذاكرة المفتوحة</h3>
            <div className="flex flex-wrap gap-2">
              {data.schema.studyGames.map(game => {
                const on = draft.studyGames.includes(game);
                return (
                  <button
                    key={game}
                    type="button"
                    aria-pressed={on}
                    onClick={() => setDraft({ ...draft, studyGames: toggle(draft.studyGames, game) })}
                    className={`rounded-xl px-4 py-2 font-black ${on ? 'bg-emerald-500 text-white' : 'bg-slate-200 text-slate-700'}`}
                  >
                    {STUDY_GAME_LABELS[game] ?? game}
                  </button>
                );
              })}
            </div>
            {draft.studyGames.length === 0 && (
              <p className="text-sm font-bold text-slate-500">لا لعبة مختارة: يبقى «المقلاع» مفتوحاً حتى لا تُقفل المذاكرة كلها.</p>
            )}
          </section>

          <section className="space-y-3">
            <h3 className="text-xl font-black text-indigo-900">تعليم القرآن</h3>
            <label className="flex items-center gap-3 font-black text-indigo-900">
              <input
                type="checkbox"
                checked={draft.allSurahs}
                onChange={e => setDraft({ ...draft, allSurahs: e.target.checked })}
                className="h-5 w-5"
              />
              فتح كل السور للزائر (بدونها تُفتح سورة الفاتحة وحدها)
            </label>
          </section>

          <section className="space-y-3">
            <h3 className="text-xl font-black text-indigo-900">إخفاء بطاقات من صفحة الزائر</h3>
            <p className="text-sm font-bold text-slate-500">البطاقة المخفية لا تظهر للزائر أبداً، ولا تؤثر على الطلاب أصحاب الحسابات.</p>
            <div className="flex flex-wrap gap-2">
              {(data.schema.hiddenCards ?? []).map(card => {
                const hidden = draft.hiddenCards.includes(card);
                return (
                  <button
                    key={card}
                    type="button"
                    aria-pressed={hidden}
                    onClick={() => setDraft({ ...draft, hiddenCards: toggle(draft.hiddenCards, card) })}
                    className={`rounded-xl px-4 py-2 font-black ${hidden ? 'bg-rose-600 text-white' : 'bg-emerald-100 text-emerald-800'}`}
                  >
                    {CARD_LABELS[card] ?? card} — {hidden ? 'مخفية' : 'ظاهرة'}
                  </button>
                );
              })}
            </div>
            {data.schema.hiddenCards && draft.hiddenCards.length >= data.schema.hiddenCards.length && (
              <p className="rounded-xl bg-red-50 p-3 text-sm font-bold text-red-700">
                تنبيه: كل البطاقات مخفية، فلن يرى الزائر أي شيء في صفحته.
              </p>
            )}
          </section>

          <section className="space-y-3">
            <h3 className="text-xl font-black text-indigo-900">بطاقات تعريفية فقط (لا تُفتح للزائر)</h3>
            <div className="flex flex-wrap gap-2">
              {data.schema.teaserCards.map(card => {
                const teaser = draft.teaserCards.includes(card);
                return (
                  <button
                    key={card}
                    type="button"
                    aria-pressed={teaser}
                    onClick={() => setDraft({ ...draft, teaserCards: toggle(draft.teaserCards, card) })}
                    className={`rounded-xl px-4 py-2 font-black ${teaser ? 'bg-slate-600 text-white' : 'bg-emerald-100 text-emerald-800'}`}
                  >
                    {CARD_LABELS[card] ?? card} — {teaser ? 'مقفلة' : 'مفتوحة'}
                  </button>
                );
              })}
            </div>
          </section>

          {notice && <p className="rounded-xl bg-indigo-50 p-3 font-bold text-indigo-800">{notice}</p>}

          <div className="flex flex-col gap-3 sm:flex-row">
            <button
              type="button"
              disabled={saving}
              onClick={() => void save(draft)}
              className="flex-1 rounded-2xl bg-gradient-to-r from-indigo-500 to-violet-600 py-4 text-lg font-black text-white shadow-xl disabled:opacity-50"
            >
              {saving ? 'جارٍ الحفظ…' : 'حفظ صلاحيات الزائر'}
            </button>
            <button
              type="button"
              disabled={saving}
              onClick={() => void save(data.schema.defaults)}
              className="rounded-2xl border-2 border-indigo-200 bg-white px-5 py-4 font-black text-indigo-700 disabled:opacity-50"
            >
              ↩️ الرجوع للإعدادات الافتراضية
            </button>
          </div>
        </div>
      )}
    </div>
  );
};

export default GuestPermissions;
