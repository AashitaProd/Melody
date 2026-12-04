/**
 * Photos chosen for a shayari card or a song picture, kept on this device (IndexedDB) by what they belong to,
 * so a saved draft opens with its photo again. They are never uploaded. Browser only; every call is best effort.
 */

const DB = "songmate-photos";
const STORE = "photos";
/** Photos are kept at most this big on their longer side: the pictures are 1080 wide. */
const MAX_SIDE = 2560;

let opening: Promise<IDBDatabase> | null = null;

function open(): Promise<IDBDatabase> {
  opening ??= new Promise<IDBDatabase>((resolve, reject) => {
    const req = indexedDB.open(DB, 1);
    req.onupgradeneeded = () => req.result.createObjectStore(STORE);
    req.onsuccess = () => resolve(req.result);
    req.onerror = () => reject(req.error);
  }).catch((err) => {
    opening = null;
    throw err;
  });
  return opening;
}

async function run<T>(mode: IDBTransactionMode, act: (store: IDBObjectStore) => IDBRequest<T>): Promise<T> {
  const db = await open();
  return new Promise<T>((resolve, reject) => {
    const req = act(db.transaction(STORE, mode).objectStore(STORE));
    req.onsuccess = () => resolve(req.result);
    req.onerror = () => reject(req.error);
  });
}

/** `shayari:<id>` or `song:<id>`. */
export type PhotoKey = `shayari:${string}` | `song:${string}`;

/** Keeps `photo` (a smaller copy when it is big) for `key`. */
export async function keepPhoto(key: PhotoKey, photo: ImageBitmap): Promise<void> {
  try {
    const k = Math.min(1, MAX_SIDE / Math.max(photo.width, photo.height));
    const canvas = document.createElement("canvas");
    canvas.width = Math.round(photo.width * k);
    canvas.height = Math.round(photo.height * k);
    canvas.getContext("2d")!.drawImage(photo, 0, 0, canvas.width, canvas.height);
    const blob = await new Promise<Blob | null>((done) => canvas.toBlob(done, "image/jpeg", 0.9));
    if (blob) await run("readwrite", (s) => s.put(blob, key));
  } catch (err) {
    console.warn("photo not kept", err);
  }
}

/** The photo kept for `key`, if this device has it. */
export async function loadPhoto(key: PhotoKey): Promise<ImageBitmap | null> {
  try {
    const blob = await run<unknown>("readonly", (s) => s.get(key));
    return blob instanceof Blob ? await createImageBitmap(blob) : null;
  } catch {
    return null;
  }
}

export async function dropPhoto(key: PhotoKey): Promise<void> {
  try {
    await run("readwrite", (s) => s.delete(key));
  } catch {
    // Nothing kept, or storage is blocked.
  }
}
