import { createClient } from '@/src/utils/supabase/client';

/**
 * Browser-side image pipeline: resize, then upload to Supabase Storage, then
 * return the storage *path*.
 *
 * Never store image bytes (base64 / data URLs) in database columns. Every
 * query that selects such a column ships the whole image as database egress.
 * That is what exhausted the original project's egress quota. The DB now
 * rejects data: and blob: values (migration 0012).
 */

export type ImageBucket =
  | 'post-media'
  | 'comment-media'
  | 'community-images'
  | 'profile-pictures'
  | 'chat-images';

export type CompressOptions = {
  /** Longest edge in pixels after resizing. */
  maxDimension?: number;
  /** 0–1 encoder quality for WebP/JPEG. */
  quality?: number;
};

/** Sensible size per use. A feed never needs 4000px photos. */
export const IMAGE_PRESETS = {
  post: { maxDimension: 1600, quality: 0.8 },
  comment: { maxDimension: 1200, quality: 0.8 },
  chat: { maxDimension: 1600, quality: 0.8 },
  banner: { maxDimension: 1600, quality: 0.8 },
  avatar: { maxDimension: 512, quality: 0.85 },
} satisfies Record<string, CompressOptions>;

async function decode(file: Blob): Promise<ImageBitmap | HTMLImageElement> {
  if (typeof createImageBitmap === 'function') {
    try {
      // 'from-image' applies EXIF rotation so phone photos aren't sideways.
      return await createImageBitmap(file, { imageOrientation: 'from-image' });
    } catch {
      /* fall through to <img> decoding */
    }
  }
  const url = URL.createObjectURL(file);
  try {
    const img = new Image();
    img.src = url;
    await img.decode();
    return img;
  } finally {
    URL.revokeObjectURL(url);
  }
}

function canvasToBlob(canvas: HTMLCanvasElement, type: string, quality: number) {
  return new Promise<Blob | null>((resolve) => canvas.toBlob(resolve, type, quality));
}

/**
 * Downscale an image so its longest edge is at most `maxDimension`, and
 * re-encode it as WebP (or JPEG where the browser can't encode WebP).
 * Returns the original file if that is already smaller.
 */
export async function compressImage(
  file: Blob,
  { maxDimension = 1600, quality = 0.8 }: CompressOptions = {},
): Promise<Blob> {
  if (!file.type.startsWith('image/')) {
    throw new Error('File must be an image');
  }
  // Animated GIFs would lose their animation on a canvas, so leave them alone.
  if (file.type === 'image/gif') return file;

  let source: ImageBitmap | HTMLImageElement;
  try {
    source = await decode(file);
  } catch {
    throw new Error('This image format is not supported. Please use JPG, PNG or WebP.');
  }

  const width = 'naturalWidth' in source ? source.naturalWidth : source.width;
  const height = 'naturalHeight' in source ? source.naturalHeight : source.height;
  const scale = Math.min(1, maxDimension / Math.max(width, height));

  const canvas = document.createElement('canvas');
  canvas.width = Math.max(1, Math.round(width * scale));
  canvas.height = Math.max(1, Math.round(height * scale));
  const ctx = canvas.getContext('2d');
  if (!ctx) return file;
  ctx.drawImage(source, 0, 0, canvas.width, canvas.height);
  if ('close' in source) source.close();

  let blob = await canvasToBlob(canvas, 'image/webp', quality);
  if (!blob || blob.type !== 'image/webp') {
    // Browsers that can't encode WebP silently return PNG. JPEG has no
    // alpha channel, so paint a white background first.
    ctx.globalCompositeOperation = 'destination-over';
    ctx.fillStyle = '#ffffff';
    ctx.fillRect(0, 0, canvas.width, canvas.height);
    blob = await canvasToBlob(canvas, 'image/jpeg', quality);
  }
  if (!blob) return file;

  return scale === 1 && blob.size >= file.size ? file : blob;
}

function extensionFor(type: string) {
  switch (type) {
    case 'image/webp': return 'webp';
    case 'image/jpeg': return 'jpg';
    case 'image/png': return 'png';
    case 'image/gif': return 'gif';
    default: return 'img';
  }
}

/**
 * Compress `file` and upload it to `bucket` under `<user_id>/`. Returns the
 * storage path, which is what gets saved in the database. Turn the path into a
 * URL at render time with the helpers in src/utils/imageUrl.ts.
 */
export async function uploadImage(
  bucket: Exclude<ImageBucket, 'chat-images'>,
  file: File | Blob,
  options?: CompressOptions,
): Promise<string> {
  const supabase = createClient();
  if (!supabase) throw new Error('Supabase client is not available');

  // getSession() reads local storage, so it costs no network round trip.
  const { data: { session } } = await supabase.auth.getSession();
  const userId = session?.user?.id;
  if (!userId) throw new Error('You must be signed in to upload images');

  const blob = await compressImage(file, options);
  const path = `${userId}/${Date.now()}-${Math.random().toString(36).slice(2, 8)}.${extensionFor(blob.type)}`;

  const { error } = await supabase.storage.from(bucket).upload(path, blob, {
    cacheControl: '31536000', // paths are unique per upload, so cache for a year
    contentType: blob.type,
    upsert: false,
  });
  if (error) throw new Error(`Image upload failed: ${error.message}`);

  return path;
}
