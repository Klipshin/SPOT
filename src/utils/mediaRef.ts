/**
 * Server-side check for image fields sent to API routes.
 *
 * Image columns may hold only a Storage path (e.g. "<user_id>/123.webp") or
 * an http(s) URL. Inline images (data: base64) bloat every query that reads
 * the row and exhausted the original project's egress. blob: URLs only work in
 * the uploader's own tab. The database enforces the same rule (migration 0012).
 * This check just returns a readable 400 error before the DB would.
 */
export const MAX_MEDIA_REF_LENGTH = 2048;

export function invalidMediaRef(value: unknown, field: string): string | null {
  if (value === null || value === undefined || value === '') return null;
  if (typeof value !== 'string') return `${field} must be a string`;
  const v = value.trim().toLowerCase();
  if (v.startsWith('data:') || v.startsWith('blob:')) {
    return `${field} must be an uploaded image path or URL, not inline image data. Upload the image to Storage first.`;
  }
  if (value.length > MAX_MEDIA_REF_LENGTH) return `${field} is too long`;
  return null;
}
