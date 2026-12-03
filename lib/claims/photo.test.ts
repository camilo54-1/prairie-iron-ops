// @vitest-environment node
import sharp from "sharp";
import { describe, expect, it } from "vitest";
import { cleanPhoto, detectImageType, PhotoError } from "@/lib/claims/photo";
import { MAX_PHOTO_BYTES } from "@/lib/claims/schema";

const solid = (width = 32, height = 24) =>
  sharp({ create: { width, height, channels: 3, background: { r: 200, g: 40, b: 40 } } });

async function photoErrorCode(input: Uint8Array, options?: { maxPixels?: number }) {
  try {
    await cleanPhoto(input, options);
    return null;
  } catch (error) {
    return error instanceof PhotoError ? error.code : "unexpected";
  }
}

describe("detectImageType (from the file's content)", () => {
  it("recognises JPEG and PNG", async () => {
    expect(detectImageType(await solid().jpeg().toBuffer())).toBe("jpg");
    expect(detectImageType(await solid().png().toBuffer())).toBe("png");
  });

  it("rejects other content whatever the file is called", async () => {
    expect(detectImageType(Buffer.from("just some text pretending to be photo.png"))).toBeNull();
    expect(detectImageType(Buffer.from("GIF89a\x01\x00\x01\x00"))).toBeNull();
    expect(detectImageType(await solid().webp().toBuffer())).toBeNull();
    expect(detectImageType(new Uint8Array())).toBeNull();
  });
});

describe("cleanPhoto", () => {
  it("accepts a JPEG and returns a JPEG", async () => {
    const result = await cleanPhoto(await solid().jpeg().toBuffer());
    expect(result.ext).toBe("jpg");
    expect(result.contentType).toBe("image/jpeg");
    expect((await sharp(result.data).metadata()).format).toBe("jpeg");
  });

  it("accepts a PNG and returns a PNG", async () => {
    const result = await cleanPhoto(await solid().png().toBuffer());
    expect(result.ext).toBe("png");
    expect((await sharp(result.data).metadata()).format).toBe("png");
  });

  it("removes GPS location and all other metadata", async () => {
    const withGps = await solid()
      .jpeg()
      .withExif({
        IFD0: { Make: "PhoneMaker", Model: "Phone 12" },
        IFD3: { GPSLatitudeRef: "N", GPSLatitude: "51/1 2/1 4/1", GPSLongitudeRef: "W", GPSLongitude: "114/1 4/1 0/1" },
      })
      .toBuffer();
    const before = await sharp(withGps).metadata();
    expect(before.exif).toBeDefined(); // the test photo really has EXIF, including GPS
    expect(before.exif!.includes(Buffer.from("PhoneMaker"))).toBe(true);

    const cleaned = await cleanPhoto(withGps);
    const after = await sharp(cleaned.data).metadata();
    expect(after.exif).toBeUndefined();
    expect(after.xmp).toBeUndefined();
    expect(after.iptc).toBeUndefined();
    expect(cleaned.data.includes(Buffer.from("PhoneMaker"))).toBe(false);
  });

  it("turns a sideways photo the right way up before removing the orientation tag", async () => {
    const sideways = await solid(40, 20).jpeg().withMetadata({ orientation: 6 }).toBuffer();
    const cleaned = await cleanPhoto(sideways);
    const after = await sharp(cleaned.data).metadata();
    expect([after.width, after.height]).toEqual([20, 40]);
    expect(after.orientation).toBeUndefined();
  });

  it("rejects a text file renamed to .jpg", async () => {
    expect(await photoErrorCode(Buffer.from("this is not really a photo.jpg"))).toBe("bad_type");
  });

  it("rejects a GIF", async () => {
    expect(await photoErrorCode(await solid().gif().toBuffer())).toBe("bad_type");
  });

  it("rejects an empty file", async () => {
    expect(await photoErrorCode(new Uint8Array())).toBe("empty");
  });

  it("rejects anything over 5 MB before decoding it", async () => {
    const tooBig = new Uint8Array(MAX_PHOTO_BYTES + 1);
    tooBig.set([0xff, 0xd8, 0xff]); // looks like a JPEG
    expect(await photoErrorCode(tooBig)).toBe("too_large");
  });

  it("rejects an image with too many pixels", async () => {
    expect(await photoErrorCode(await solid(20, 20).png().toBuffer(), { maxPixels: 100 })).toBe("too_many_pixels");
  });

  it("rejects a file that starts like a JPEG but isn't one", async () => {
    const fake = Buffer.concat([Buffer.from([0xff, 0xd8, 0xff, 0xe0]), Buffer.from("garbage".repeat(50))]);
    expect(await photoErrorCode(fake)).toBe("unreadable");
  });
});
