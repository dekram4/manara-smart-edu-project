
export enum AdminMenuType {
  DASHBOARD = 'DASHBOARD',
  ACADEMIC_SETTINGS = 'ACADEMIC_SETTINGS',
  STUDENT_MANAGEMENT = 'STUDENT_MANAGEMENT',
  TEACHER_MANAGEMENT = 'TEACHER_MANAGEMENT',
  CONTENT_MANAGEMENT = 'CONTENT_MANAGEMENT',
  QUIZ_MANAGEMENT = 'QUIZ_MANAGEMENT',
  REPORTS = 'REPORTS',
  SYSTEM_SETTINGS = 'SYSTEM_SETTINGS',
}

export enum StudentModuleType {
  EXPLANATION = 'EXPLANATION',
  AVATAR_INTERACTION = 'AVATAR_INTERACTION',
  PERSONALITY = 'PERSONALITY',
  PROBLEM_SOLVING = 'PROBLEM_SOLVING',
  QUIZ = 'QUIZ',
  LIVE_MEETING = 'LIVE_MEETING',
  CHAT = 'CHAT',
  ACCOUNT = 'ACCOUNT',
  ENTERTAINMENT = 'ENTERTAINMENT',
  VIDEOS = 'VIDEOS', // 🎬 فيديوهات المعلم
}

export enum ParentMenuType {
  DASHBOARD = 'DASHBOARD',
  CHILDREN = 'CHILDREN',
  ADD_CHILDREN = 'ADD_CHILDREN',
  PERMISSION_PACKAGES = 'PERMISSION_PACKAGES',
  CERTIFICATES = 'CERTIFICATES',
  SETTINGS = 'SETTINGS',
  CHAT = 'CHAT',
}

export enum TeacherMenuType {
  DASHBOARD = 'DASHBOARD',
  ACADEMIC_SETTINGS = 'ACADEMIC_SETTINGS',
  CONTENT_MANAGEMENT = 'CONTENT_MANAGEMENT',
  VIDEO_MANAGEMENT = 'VIDEO_MANAGEMENT',
  QUIZ_MANAGEMENT = 'QUIZ_MANAGEMENT',
  DUEL_QUESTIONS = 'DUEL_QUESTIONS',
  CARD_PERMISSIONS = 'CARD_PERMISSIONS',
  ACCOUNT_MANAGEMENT = 'ACCOUNT_MANAGEMENT',
  PERMISSION_PACKAGES = 'PERMISSION_PACKAGES',
  REPORTS = 'REPORTS',
  CERTIFICATES = 'CERTIFICATES',
  MY_ACCOUNT = 'MY_ACCOUNT',
}

export interface StudentAppearance {
  shape: string;
  color: string;
  outfit: string;
  /** Full-body customizer slots. Legacy records only have shape/color/outfit. */
  top?: string;
  bottom?: string;
  shoes?: string;
  hair?: string;
  /** Optional hair colour for the 3D avatar customizer. */
  hairColor?: string;
  skinTone?: string;
  accessory?: string;
  /** Ready Player Me avatar exported from the student's full-body creator. */
  readyPlayerMeAvatarUrl?: string;
  readyPlayerMeAvatarId?: string;
  readyPlayerMeAvatarImageUrl?: string;
}

export enum QuizType {
  PERIODIC = 'periodic',
  TEACHER = 'teacher',
}

export interface StudentInfo {
  id: string;
  name: string;
  /** Student-selected gender, used for the student avatar/emoji. */
  gender?: 'male' | 'female';
  /** Optional student-created avatar appearance. Legacy students use gender defaults. */
  appearance?: StudentAppearance;
  username?: string;
  password: string;
  parentPhoneNumber: string;
  parentId?: string;
  nationalId?: string; // رقم الهوية
  primaryGrade: string; // الصف الأساسي
  // كل صف له enrollments خاصة به
  gradeEnrollments: {
    grade: string;
    enrollments: {
      id?: string;
      subject: string;
      term: string;
      unit: string;
    }[];
  }[];
  /**
   * المواد المسموح للطالب بدخولها، من مواد معلمه.
   *
   * غيابها — أو كونها فارغة — يعني «جميع المواد»، وهو سلوك النظام قبل
   * وجود هذا الحقل. فكل طالب مسجَّل اليوم يبقى على حاله بلا ترحيل، ولا
   * يُغلَق على أحد بابٌ كان مفتوحاً له بمجرّد إضافة الحقل.
   *
   * ولم تُستعمل قيمة نصّية خاصة مثل `"ALL"`: مصفوفة فارغة تقولها بلا
   * حالة ثانية يتذكّرها كل قارئ للحقل — وأيّ قارئ ينساها يفتح كل المواد
   * بدل أن يغلقها، وهو الاتجاه الآمن للخطأ.
   */
  assignedSubjects?: string[];
  studentIdNumber?: string;
  createdAt: string;
  lastActivity: string;
  canChangeGrade?: boolean;
  /** Explicit teacher assignment. Presence is authoritative, including ''. */
  teacherId?: string;
  createdBy?: string;
  createdByName?: string;
  permissionPackageId?: string;
  /** باقةُ الاشتراك: الحالةُ الابتدائية لبطاقاته، و«صلاحيات البطاقات» تغلبها. */
  subscriptionPlan?: string;
  quizResults?: QuizResult[]; // نتائج الاختبارات
  // للتوافقية مع الكود القديم
  grade?: string;
  subject?: string;
  term?: string;
  unit?: string;
  enrollments?: any[];
  /** Shared progress snapshot shown to teachers and parents. */
  gamification?: StudentGamification;
  /** عددُ مرّات دخول التطبيق — يكتبه الخادم عند كل دخول (`/auth/student/session`). */
  loginCount?: number;
  /** آخرُ دخولٍ للتطبيق، بتوقيت الخادم. */
  lastLoginAt?: string;
}

export interface StudentGamification {
  xp: number;
  gems: number;
  level: number;
  levelProgress: number;
  streak: number;
  totalQuizzes: number;
  totalLessons: number;
  totalGames: number;
  achievementsCount: number;
  averageScore: number;
  lastQuizAt?: string;
  lastQuizPercentage?: number;
  xpBonus200GrantedAt?: string;
  updatedAt: string;
}

export interface GradeConfig {
  grade: string;
  subjects: {
    subject: string;
    enrollments: {
      id?: string;
      term?: string;
      unit?: string;
    }[];
  }[];
}

// البنية الهرمية: صف → مادة → فصل → وحدة → درس
//
// كان بين الصف والمادة مستوىً يُعرض باسم «الترم»، وقد أُزيل من النظام
// كله. الإعدادات المحفوظة قبل ذلك تُرحَّل بـ scripts/drop-atram.mjs.
export interface HierarchicalConfig {
  grade: string;
  subjects: {
    subject: string;
    terms: {
      term: string;
      units: string[];
      /**
       * أسماء الدروس داخل كل وحدة، مفهرسة باسم الوحدة.
       *
       * حقل إضافي اختياري عن قصد: تحويل `units` نفسها من نصوص إلى كائنات
       * كان سيتطلب ترحيل كل الإعدادات المخزّنة لدى كل معلم، ويكسر قراءتها
       * في تطبيق الطالب وفي إدارة المحتوى. بهذا الشكل تبقى البيانات
       * القديمة صالحة كما هي، وتظهر قائمة الدروس فقط حيث أضافها المعلم.
       */
      lessons?: Record<string, string[]>;
    }[];
  }[];
  createdBy?: string; // معرف المعلم الذي أنشأ هذا الإعداد
  createdByName?: string; // اسم المعلم
  createdAt?: string; // تاريخ الإنشاء
  createdByAdmin?: boolean; // true إذا أنشأه المشرف للمعلم
  copiedFrom?: string; // معرف المنشئ الأصلي (عند النسخ)
  copiedFromName?: string; // اسم المنشئ الأصلي
}

export interface LessonConfig {
  id: string;
  grade: string;
  subject: string;
  term: string;
  unit: string;
  /**
   * اسم الدرس داخل الوحدة — المستوى السادس في التسلسل.
   *
   * اختياري عن قصد: كل سجل قديم حُفظ قبل وجود هذا الحقل يبقى صالحاً
   * ويُقرأ كما هو. وتطبيق الطالب يقرأ `lesson` أولاً أصلاً، فلا يحتاج
   * أي تغيير ليستفيد منه.
   */
  lesson?: string;
  explanationVideoUrl?: string;
  explanationVideoType?: 'embed' | 'mp4';
  explanationVideos?: LessonVideo[];
  avatarInteractionUrl?: string;
  liveMeetingUrl?: string;
  lessonContent: string;
  createdAt: string;
  /** آخر تعديل — تفاضل به المزامنةُ بين نسخة الجهاز ونسخة الخادم. */
  updatedAt?: string;
  createdBy: string;
  createdByName?: string; // اسم المعلم
  hierarchicalConfigId?: string; // معرف الإعداد الأكاديمي المرتبط
}

export interface LessonVideo {
  id: string;
  url: string;
  sourceType: 'embed' | 'mp4';
  title?: string;
  createdAt?: string;
}

export interface QuizQuestion {
  id: string;
  question: string;
  options: string[];
  correctAnswer: string;
  lessonId: string;
  grade: string;
  subject: string;
  term: string;
  unit: string;
  quizType: QuizType;
  /** Present for questions belonging to a created quiz; legacy questions may omit it. */
  quizId?: string;
  createdAt: string;
  source?: string;
  variation?: number;
}

// 🎯 نوع جديد: اختبار منشأ بواسطة المشرف
export interface CreatedQuiz {
  id: string;
  title: string;
  grade: string;
  subject: string;
  term: string;
  unit: string;
  /**
   * اسم الدرس الذي يخصّه الاختبار داخل الوحدة — المستوى السادس من الهيكل.
   *
   * اختياري لأن الاختبارات المنشأة قبل إضافة هذا المستوى لا تحمله، وهي
   * تبقى صالحة على مستوى الوحدة كما كانت.
   */
  lesson?: string;
  quizType: QuizType;
  questionCount: number;
  isActive: boolean; // مفعل أم لا
  questions: QuizQuestion[];
  /** How the quiz was created; legacy quizzes infer this from their questions. */
  creationMode?: 'manual' | 'ai';
  /** Periodic quiz number within the same owner and academic path. */
  periodicNumber?: number;
  /**
   * هل يُعيد الطالب هذا الاختبار؟
   *
   * مشتقّة من مستواه: اختبار درسٍ بعينه تدريبيّ يُعاد، واختبار الوحدة
   * شاملٌ يُؤدّى مرة. مكتوبة في السجلّ ليقرأها التقرير والخادم مباشرة،
   * والتنفيذ يجري على `quizType` الذي يقرؤه تطبيق الطالب.
   */
  isRepeatable?: boolean;
  allowRetake?: boolean;
  /** Number of questions shown to one student from the question bank. */
  questionsPerAttempt?: number;
  /** Tombstone used to keep a deleted quiz from returning during sync. */
  deleted?: boolean;
  deletedAt?: string;
  createdAt: string;
  createdBy: string;
  createdByName?: string;
  lastModified?: string;
}

export interface QuizResult {
  id: string;
  studentId: string;
  studentName: string;
  quizId: string;
  quizType: string;
  subject: string;
  unit: string;
  grade: string;
  score: number;
  total: number;
  percentage: number;
  level: string;
  feedback: string;
  details: {
    question: string;
    userAnswer: string;
    correctAnswer: string;
    isCorrect: boolean;
  }[];
  createdAt: string;
  quizTitle?: string;
  attemptNumber?: number;
  isRetake?: boolean;
}

export interface ParentInfo {
  id: string;
  name: string;
  username: string;
  password: string;
  phoneNumber: string;
  nationalId?: string; // رقم الهوية
  children: StudentInfo[];
  mustChangePassword?: boolean;
  createdAt: string;
  lastLogin: string;
  createdBy?: string; // teacher ID who created this parent
  createdByName?: string; // teacher name
  parentPermissions?: Partial<Permissions['parent']>; // صلاحيات مخصصة يمنحها المعلم لولي الأمر
  permissionPackageId?: string;
  /**
   * صفُّ أبناء ولي الأمر، يختاره المعلم عند إنشائه. حين يُضبط يظهر الصفّ
   * تلقائياً في نموذج «إضافة ابن» عند ولي الأمر ولا يُختار هناك.
   */
  defaultGrade?: string;
}

export interface ChatMessage {
  id: string;
  senderId: string;
  senderName: string;
  grade: string;
  subject?: string;
  message: string;
  timestamp: string;
  isSystem: boolean;
}

export interface InteractionRecord {
  id: string;
  studentId: string;
  studentName: string;
  lessonId?: string;
  grade?: string;
  subject?: string;
  unit?: string;
  action: 'avatar_open' | 'avatar_close' | 'video_play' | 'other';
  timestamp: string;
}

export interface SystemStats {
  totalStudents: number;
  totalParents: number;
  activeStudents: number;
  totalQuizzesTaken: number;
  averageQuizScore: number;
  recentActivities: {
    studentName: string;
    activity: string;
    time: string;
    grade: string;
  }[];
  lessonsCount: number;
  subjectsCount: number;
  gradesCount: number;
}

export interface ReportData {
  reportId: string;
  type: 'students' | 'quizzes' | 'lessons' | 'parents';
  title: string;
  data: any[];
  generatedAt: string;
  generatedBy: string;
}

export interface AdminSettings {
  chatEnabled: boolean;
  allowGradeChange: boolean;
  maxStudentsPerParent: number;
  quizPassingScore: number;
  adminUsername?: string;
  adminPassword?: string;
  adminContactInfo?: string;
}

export interface StudentProgress {
  studentId: string;
  subject: string;
  unit: string;
  term: string;
  completionPercentage: number;
  explanationCompleted: boolean;
  avatarInteractionCompleted: boolean;
  problemSolvingCompleted: boolean;
  quizCompleted: boolean;
  quizScore?: number;
  lastActivityTime: string;
}

export interface SubjectPerformance {
  subject: string;
  averageScore: number;
  quizzesCount: number;
  lastActivity: string;
  units: {
    unit: string;
    score: number;
    completed: boolean;
  }[];
}

export interface CertificateRecord {
  id: string;
  studentId: string;
  studentName: string;
  teacherId: string;
  teacherName: string;
  type: 'excellence' | 'appreciation' | 'participation';
  subject: string;
  grade: string;
  term: string;
  date: string;
  average: number;
  /**
   * من أين جاءت الدرجة المطبوعة: عنوانُ الاختبار الذي اختاره المعلم.
   * غيابها يعني متوسط اختبارات المعلم في المادة.
   */
  scoreLabel?: string;
  note?: string;
  /** من أصدرها: اسمُ المستخدم الذي كان مسجّلاً حين صدرت — معلّماً أو مشرفاً. */
  issuedBy?: string;
  issuedByRole?: 'teacher' | 'admin';
}

export interface TeacherInfo {
  id: string;
  name: string;
  username: string;
  password: string;
  teacherId: string; // هوية المعلم (رقم الهوية)
  subject?: string; // المادة
  createdAt: string;
  createdBy: string; // المشرف الذي أنشأه
  lastActivity: string;
  mustChangePassword: boolean; // إجبار تغيير كلمة المرور عند أول دخول
  permissionPackageId?: string;
}

export interface TeacherStats {
  totalParents: number;
  totalStudents: number;
  totalAcademicConfigs: number;
  lastActivity: string;
}

// نظام الصلاحيات
export interface TeacherPermissions {
    canManageAcademicSettings: boolean; // إضافة/تعديل الإعدادات الأكاديمية
    canEditGeneralSettings: boolean; // تعديل الإعدادات العامة من المشرف
    canManageContent: boolean; // إضافة/تعديل المحتوى
    canManageVideos: boolean; // إضافة/تعديل الفيديوهات
    canCreateParents: boolean; // إنشاء أولياء أمور
    canEditParents: boolean; // تعديل أولياء أمور
    canDeleteParents: boolean; // حذف أولياء أمور
    canManageParentPermissions: boolean; // منح صلاحيات مخصصة لولي الأمر
    canCreatePermissionPackages: boolean; // إنشاء بكجات صلاحيات
    canCreateStudents: boolean; // إنشاء طلاب
    canEditStudents: boolean; // تعديل طلاب
    canDeleteStudents: boolean; // حذف طلاب
    canViewReports: boolean; // عرض التقارير
    canManageQuizzes: boolean; // إدارة الاختبارات
    maxParents: number; // الحد الأقصى لأولياء الأمور، -1 = غير محدود
    maxStudents: number; // الحد الأقصى للطلاب، -1 = غير محدود
    maxContent: number; // الحد الأقصى للدروس، -1 = غير محدود
    maxVideos: number; // الحد الأقصى للفيديوهات، -1 = غير محدود
    maxStorageMb: number; // مساحة الفيديوهات بالميجابايت، -1 = غير محدود
}

export interface ParentPermissions {
    canCreateStudents: boolean; // إنشاء أبناء
    canEditStudents: boolean; // تعديل بيانات الأبناء
    canDeleteStudents: boolean; // حذف أبناء
    canResetStudentPassword: boolean; // إعادة تعيين كلمة مرور الأبناء
    canViewReports: boolean; // عرض التقارير والإحصائيات
    canChangeGrade: boolean; // تغيير الصف للطالب
    canChatWithSupport: boolean; // التواصل مع الدعم
    canCreatePermissionPackages: boolean; // إنشاء بكجات صلاحيات
    maxStudents: number; // الحد الأقصى للأبناء، -1 = غير محدود
}

export interface Permissions {
  // صلاحيات المعلمين
  teacher: TeacherPermissions;
  // صلاحيات أولياء الأمور
  parent: ParentPermissions;
  // صلاحيات الطلاب
  student: {
    canChangeGrade: boolean; // تغيير الصف
    canAccessChat: boolean; // الوصول للشات
    canAccessLiveMeeting: boolean; // الوصول للقاءات المباشرة
    canRetakeQuiz: boolean; // إعادة الاختبار
    canViewSolutions: boolean; // عرض الحلول
    canDownloadCertificates: boolean; // تحميل الشهادات
  };
}

export type PermissionPackageRole = 'teacher' | 'parent' | 'student';

export interface PermissionPackage {
  id: string;
  name: string;
  description?: string;
  role: PermissionPackageRole;
  permissions: TeacherPermissions | ParentPermissions | Permissions['student'];
  createdAt: string;
  updatedAt: string;
  /** Missing owner metadata means the package was created by the admin. */
  ownerRole?: 'admin' | 'teacher' | 'parent';
  ownerId?: string;
  ownerName?: string;
}
