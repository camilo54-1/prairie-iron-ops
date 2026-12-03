import "server-only";

// Checks and cleans a customer's claim photo before it is stored.
//
// 1. The real file type comes from the file's first bytes, never from its name
//    or the type the browser claims. Only JPEG and PNG are accepted.
// 2. The image is fully decoded and written out again as a fresh JPEG or PNG.
//    This removes ALL metadata, including the GPS location phones often add,
//    and drops anything hidden inside the file. It also turns the image the
//    right way up first, since that information is in the metadata we remove.
//    Trade-off: the camera's "date taken" is lost (it is easy to fake anyway),
//    and colours are converted to standard sRGB with a small re-compression.
// 3. Very large images are refused before decoding (size) and while decoding
//    (pixel count), so a small file that expands to a huge image can't exhaust memory.

import sharp from "sharp";
import { MAX_PHOTO_BYTES } from "@/lib/claims/schema";

/** The private Storage bucket (created in supabase/migrations/20261202200000_claim_form.sql). */
export const PHOTO_BUCKET = "claim-photos";

export type PhotoKind = "jpg" | "png";

export type PhotoErrorCode = "empty" | "too_large" | "bad_type" | "too_many_pixels" | "unreadable";

export class PhotoError extends Error {
  constructor(public readonly code: PhotoErrorCode) {
    super(code);
    this.name = "PhotoError";
  }
}

export const PHOTO_ERROR_MESSAGES: Record<PhotoErrorCode, string> = {
  empty: "Please attach a photo.",
  too_large: "The photo is larger than 5 MB. Please choose a smaller one.",
  bad_type: "The photo must be a JPG or PNG image.",
  too_many_pixels: "The photo's dimensions are too large. Please choose a smaller one.",
  unreadable: "We couldn't read that photo. Please try a different JPG or PNG.",
};

const MAX_PIXELS = 50_000_000; // e.g. 8,000 x 6,000; covers phone cameras up to ~48 MP

const JPEG_MAGIC = [0xff, 0xd8, 0xff];
const PNG_MAGIC = [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a];

const startsWith = (bytes: Uint8Array, magic: number[]) =>
  bytes.length >= magic.length && magic.every((byte, i) => bytes[i] === byte);

/** Detects JPEG or PNG from the file's content. Returns null for anything else. */
export function detectImageType(bytes: Uint8Array): PhotoKind | null {
  if (startsWith(bytes, JPEG_MAGIC)) return "jpg";
  if (startsWith(bytes, PNG_MAGIC)) return "png";
  return null;
}

export type CleanPhoto = {
  data: Buffer;
  ext: PhotoKind;
  contentType: "image/jpeg" | "image/png";
};

/** Validates the photo and returns a re-encoded copy with no metadata. Throws PhotoError. */
export async function cleanPhoto(
  input: Uint8Array,
  options: { maxPixels?: number } = {},
): Promise<CleanPhoto> {
  if (input.length === 0) throw new PhotoError("empty");
  if (input.length > MAX_PHOTO_BYTES) throw new PhotoError("too_large");

  const ext = detectImageType(input);
  if (!ext) throw new PhotoError("bad_type");

  let data: Buffer;
  try {
    // rotate() with no angle applies the photo's orientation before it is removed.
    // sharp writes no metadata unless asked to, so the output has no EXIF, GPS or XMP.
    const image = sharp(input, {
      limitInputPixels: options.maxPixels ?? MAX_PIXELS,
      failOn: "error",
    }).rotate();
    data =
      ext === "jpg"
        ? await image.jpeg({ quality: 85 }).toBuffer()
        : await image.png({ compressionLevel: 9 }).toBuffer();
  } catch (error) {
    const message = error instanceof Error ? error.message : "";
    throw new PhotoError(/pixel limit/i.test(message) ? "too_many_pixels" : "unreadable");
  }

  // Re-encoding a PNG can occasionally make it bigger than the original.
  if (data.length > MAX_PHOTO_BYTES) throw new PhotoError("too_large");

  return { data, ext, contentType: ext === "jpg" ? "image/jpeg" : "image/png" };
}
