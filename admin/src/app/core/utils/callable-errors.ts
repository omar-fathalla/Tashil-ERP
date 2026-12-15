export function mapCallableErrorMessage(
  error: unknown,
  fallback = 'تعذر تنفيذ العملية. يرجى المحاولة مرة أخرى.',
): string {
  if (typeof error !== 'object' || error === null) {
    return fallback;
  }

  const code = 'code' in error ? String((error as { code?: unknown }).code) : '';
  const details =
    'details' in error && typeof (error as { details?: unknown }).details === 'object'
      ? ((error as { details?: Record<string, unknown> }).details ?? null)
      : null;

  const reason = details && typeof details['reason'] === 'string' ? details['reason'] : '';
  if (reason === 'unit_in_use') {
    return 'لا يمكن حذف هذه الوحدة لوجود منتجات مرتبطة بها.';
  }
  if (reason === 'category_in_use') {
    return 'لا يمكن حذف هذا التصنيف لوجود منتجات أو تصنيفات فرعية مرتبطة به.';
  }
  if (reason === 'unit_decimals_lowered') {
    return 'لا يمكن تقليل الخانات العشرية لوحدة مستخدمة في منتجات حالية.';
  }

  switch (code) {
    case 'functions/permission-denied':
    case 'permission-denied':
      return 'ليس لديك صلاحية تنفيذ هذا الإجراء.';
    case 'functions/aborted':
    case 'aborted':
      return 'تم تعديل هذا السجل من جلسة أخرى. حدّث البيانات ثم أعد المحاولة.';
    case 'functions/already-exists':
    case 'already-exists':
      return 'هذا السجل أو الباركود مستخدم بالفعل.';
    case 'functions/failed-precondition':
    case 'failed-precondition':
      return error instanceof Error && error.message
        ? error.message
        : 'لا يمكن إتمام العملية لعدم استيفاء الشروط المطلوبة.';
    case 'functions/invalid-argument':
    case 'invalid-argument':
      return 'البيانات المدخلة غير صالحة. راجع الحقول المطلوبة.';
    case 'functions/not-found':
    case 'not-found':
      return 'العنصر المطلوب غير موجود أو تم حذفه.';
    case 'functions/unauthenticated':
    case 'unauthenticated':
      return 'انتهت الجلسة. يرجى إعادة تسجيل الدخول.';
    default:
      return error instanceof Error && error.message ? error.message : fallback;
  }
}
