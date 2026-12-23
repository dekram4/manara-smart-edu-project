import React, { useEffect, useRef, useState } from 'react';
import { Check as IconCheck, ImageUp as IconImageUp, RotateCcw as IconRotateCcw, X as IconX } from 'lucide-react';
import { managementRequest } from '../../utils/managementApi';

/**
 * صورُ المعلم في تطبيق الطالب: شعارٌ وصورُ بطاقات الرئيسية.
 *
 * المشرفُ يختار صورةً لأيّ خانةٍ فتظهر لطلاب هذا المعلم وحدهم، و«الأصلية»
 * تعيدها كما كانت. وما لم يُغيَّر يبقى على صورة التطبيق.
 *
 * ولكل بطاقةٍ اسمٌ يُكتب هنا فيظهر كما هو في العربية والإنجليزية؛ وخانةُ
 * الاسم الفارغة تعني اسمَ البطاقة في التطبيق. (يحتاج تطبيق الطالب ١.١.٧١+.)
 */
type Slot = { id: string; label: string };
type Branding = {
  teacherId: string;
  images: Record<string, string>;
  names?: Record<string, string>;
  updatedAt?: string;
} | null;
type BrandingResponse = {
  branding: Branding;
  schema: { slots: Slot[]; maxBytes: number; nameMax?: number };
};

const ACCEPT = 'image/png,image/jpeg,image/webp';

interface Props {
  teacherId: string;
  teacherName: string;
  onClose: () => void;
}

const TeacherBrandingDialog: React.FC<Props> = ({ teacherId, teacherName, onClose }) => {
  const [slots, setSlots] = useState<Slot[]>([]);
  const [maxBytes, setMaxBytes] = useState(3 * 1024 * 1024);
  const [images, setImages] = useState<Record<string, string>>({});
  const [names, setNames] = useState<Record<string, string>>({});
  const [drafts, setDrafts] = useState<Record<string, string>>({});
  const [nameMax, setNameMax] = useState(40);
  const [loading, setLoading] = useState(true);
  const [busySlot, setBusySlot] = useState<string | null>(null);
  const [error, setError] = useState('');
  const [notice, setNotice] = useState('');
  const inputs = useRef<Record<string, HTMLInputElement | null>>({});

  const apply = (response: BrandingResponse) => {
    setSlots(response.schema.slots);
    setMaxBytes(response.schema.maxBytes);
    setImages(response.branding?.images ?? {});
    const saved = response.branding?.names ?? {};
    setNames(saved);
    setDrafts(saved);
    if (response.schema.nameMax) setNameMax(response.schema.nameMax);
  };

  useEffect(() => {
    let alive = true;
    managementRequest<BrandingResponse>(`/api/admin/teacher-branding/${encodeURIComponent(teacherId)}`)
      .then((response) => alive && apply(response))
      .catch((err: Error) => alive && setError(err.message))
      .finally(() => alive && setLoading(false));
    return () => {
      alive = false;
    };
  }, [teacherId]);

  const upload = async (slot: Slot, file: File) => {
    setError('');
    setNotice('');
    if (!ACCEPT.split(',').includes(file.type)) {
      setError('اختر صورة PNG أو JPG أو WEBP.');
      return;
    }
    if (file.size > maxBytes) {
      setError(`حجم الصورة أكبر من ${Math.round(maxBytes / 1024 / 1024)} ميغابايت.`);
      return;
    }
    setBusySlot(slot.id);
    try {
      const response = await managementRequest<BrandingResponse>(
        `/api/admin/teacher-branding/${encodeURIComponent(teacherId)}/${slot.id}`,
        { method: 'POST', body: file, headers: { 'Content-Type': file.type } },
      );
      apply(response);
      setNotice(`تم تغيير «${slot.label}». تظهر لطلاب المعلم عند فتح التطبيق.`);
    } catch (err) {
      setError((err as Error).message);
    } finally {
      setBusySlot(null);
      const input = inputs.current[slot.id];
      if (input) input.value = '';
    }
  };

  const reset = async (slot: Slot) => {
    if (!window.confirm(`إرجاع «${slot.label}» إلى الصورة الأصلية؟`)) return;
    setError('');
    setNotice('');
    setBusySlot(slot.id);
    try {
      const response = await managementRequest<BrandingResponse>(
        `/api/admin/teacher-branding/${encodeURIComponent(teacherId)}/${slot.id}`,
        { method: 'DELETE' },
      );
      apply(response);
      setNotice(`عادت «${slot.label}» إلى الصورة الأصلية.`);
    } catch (err) {
      setError((err as Error).message);
    } finally {
      setBusySlot(null);
    }
  };

  const saveName = async (slot: Slot, value: string) => {
    setError('');
    setNotice('');
    setBusySlot(slot.id);
    const name = value.trim();
    try {
      const response = await managementRequest<BrandingResponse>(
        `/api/admin/teacher-branding/${encodeURIComponent(teacherId)}/${slot.id}/name`,
        {
          method: 'PUT',
          body: JSON.stringify({ name }),
          headers: { 'Content-Type': 'application/json' },
        },
      );
      apply(response);
      setNotice(name
        ? `صار اسم البطاقة «${name}» بدل «${slot.label}».`
        : `عاد اسم البطاقة إلى «${slot.label}».`);
    } catch (err) {
      setError((err as Error).message);
    } finally {
      setBusySlot(null);
    }
  };

  const changed = Object.keys(images).length + Object.keys(names).length;

  return (
    <div
      className="fixed inset-0 z-50 flex items-center justify-center bg-black/50 p-4"
      role="dialog"
      aria-modal="true"
      aria-label={`صور ${teacherName}`}
      onClick={(event) => event.target === event.currentTarget && onClose()}
    >
      <div className="flex max-h-[90vh] w-full max-w-4xl flex-col overflow-hidden rounded-[30px] bg-white shadow-2xl" dir="rtl">
        <div className="flex items-start justify-between gap-4 border-b border-purple-100 p-6">
          <div>
            <h2 className="text-2xl font-black text-purple-900">الشعار وصور البطاقات — {teacherName}</h2>
            <p className="mt-1 text-sm text-purple-600">
              الصورة والاسم الجديدان يظهران لطلاب هذا المعلم وحدهم، والاسم نفسه في العربية والإنجليزية. وما لا تغيّره يبقى كما هو في التطبيق.
            </p>
            <p className="mt-1 text-xs text-purple-400">
              {changed === 0
                ? 'لم يُغيَّر شيء بعد.'
                : `صور مغيَّرة: ${Object.keys(images).length} — أسماء مغيَّرة: ${Object.keys(names).length}`}
            </p>
          </div>
          <button
            type="button"
            onClick={onClose}
            className="rounded-xl bg-purple-50 p-3 text-purple-700 hover:bg-purple-100"
            title="إغلاق"
          >
            <IconX className="h-5 w-5" aria-hidden="true" />
          </button>
        </div>

        {(error || notice) && (
          <div className={`mx-6 mt-4 whitespace-pre-line rounded-2xl p-3 text-sm font-bold ${error ? 'bg-red-50 text-red-700' : 'bg-green-50 text-green-700'}`}>
            {error || notice}
          </div>
        )}

        <div className="overflow-y-auto p-6">
          {loading ? (
            <p className="p-10 text-center font-bold text-purple-400">جارٍ التحميل…</p>
          ) : (
            <div className="grid grid-cols-2 gap-4 sm:grid-cols-3 lg:grid-cols-4">
              {slots.map((slot) => {
                const custom = images[slot.id];
                const busy = busySlot === slot.id;
                return (
                  <div
                    key={slot.id}
                    className={`flex flex-col rounded-[22px] border-2 p-3 ${custom ? 'border-amber-300 bg-amber-50' : 'border-purple-100 bg-white'}`}
                  >
                    <div className="flex aspect-square items-center justify-center overflow-hidden rounded-2xl bg-gradient-to-br from-slate-50 to-purple-50">
                      <img
                        src={custom || `/branding-defaults/${slot.id}.png`}
                        alt={slot.label}
                        className="max-h-full max-w-full object-contain"
                        loading="lazy"
                      />
                    </div>
                    <p className="mt-2 text-center text-sm font-black text-purple-900">
                      {names[slot.id] || slot.label}
                    </p>
                    <p className={`text-center text-xs font-bold ${custom ? 'text-amber-700' : 'text-slate-400'}`}>
                      {custom ? 'صورة مخصّصة' : 'الصورة الأصلية'}
                    </p>
                    {slot.id !== 'logo' && (
                      <div className="mt-2 flex gap-1">
                        <input
                          type="text"
                          value={drafts[slot.id] ?? ''}
                          maxLength={nameMax}
                          placeholder={slot.label}
                          aria-label={`اسم بطاقة ${slot.label}`}
                          disabled={busySlot !== null}
                          onChange={(event) => setDrafts((d) => ({ ...d, [slot.id]: event.target.value }))}
                          onKeyDown={(event) => {
                            if (event.key === 'Enter' && (drafts[slot.id] ?? '').trim() !== (names[slot.id] ?? '')) {
                              void saveName(slot, drafts[slot.id] ?? '');
                            }
                          }}
                          className={`min-w-0 flex-1 rounded-xl border px-2 py-1.5 text-xs font-bold text-purple-900 placeholder:text-slate-300 focus:outline-none focus:ring-2 focus:ring-purple-300 ${names[slot.id] ? 'border-amber-300 bg-white' : 'border-purple-100 bg-white'}`}
                        />
                        {(drafts[slot.id] ?? '').trim() !== (names[slot.id] ?? '') && (
                          <button
                            type="button"
                            disabled={busySlot !== null}
                            onClick={() => void saveName(slot, drafts[slot.id] ?? '')}
                            className="rounded-xl bg-green-600 px-2 text-white hover:bg-green-700 disabled:opacity-50"
                            title="حفظ الاسم"
                          >
                            <IconCheck className="h-4 w-4" aria-hidden="true" />
                          </button>
                        )}
                        {names[slot.id] && (drafts[slot.id] ?? '').trim() === names[slot.id] && (
                          <button
                            type="button"
                            disabled={busySlot !== null}
                            onClick={() => void saveName(slot, '')}
                            className="rounded-xl bg-slate-100 px-2 text-slate-700 hover:bg-slate-200 disabled:opacity-50"
                            title="إرجاع الاسم الأصلي"
                          >
                            <IconRotateCcw className="h-4 w-4" aria-hidden="true" />
                          </button>
                        )}
                      </div>
                    )}
                    <input
                      ref={(element) => {
                        inputs.current[slot.id] = element;
                      }}
                      type="file"
                      accept={ACCEPT}
                      className="hidden"
                      onChange={(event) => {
                        const file = event.target.files?.[0];
                        if (file) void upload(slot, file);
                      }}
                    />
                    <div className="mt-2 flex gap-2">
                      <button
                        type="button"
                        disabled={busy || busySlot !== null}
                        onClick={() => inputs.current[slot.id]?.click()}
                        className="flex flex-1 items-center justify-center gap-1 rounded-xl bg-purple-600 px-2 py-2 text-xs font-black text-white hover:bg-purple-700 disabled:opacity-50"
                      >
                        <IconImageUp className="h-4 w-4" aria-hidden="true" />
                        {busy ? 'جارٍ الرفع…' : 'تغيير'}
                      </button>
                      {custom && (
                        <button
                          type="button"
                          disabled={busySlot !== null}
                          onClick={() => void reset(slot)}
                          className="rounded-xl bg-slate-100 px-2 py-2 text-slate-700 hover:bg-slate-200 disabled:opacity-50"
                          title="إرجاع الصورة الأصلية"
                        >
                          <IconRotateCcw className="h-4 w-4" aria-hidden="true" />
                        </button>
                      )}
                    </div>
                  </div>
                );
              })}
            </div>
          )}
          <p className="mt-6 text-center text-xs text-purple-400">
            يُفضّل صورة مربّعة بخلفية شفافة (PNG)، بحجم أقصاه {Math.round(maxBytes / 1024 / 1024)} ميغابايت.
            اكتب اسم البطاقة ثم اضغط ✓ للحفظ، واتركه فارغاً لاسمها الأصلي. الأسماء تظهر في تطبيق الطالب من الإصدار 1.1.71.
            أيقونة التطبيق على شاشة الجوال لا تتغيّر من هنا.
          </p>
        </div>
      </div>
    </div>
  );
};

export default TeacherBrandingDialog;
