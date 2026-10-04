/**
 * Business API over the session manager (T-52): SYNC / PIN / DELETE and
 * chunked file download (contract §2.3 DOWNLOAD_FILE/FILE_CHUNK).
 */
import { b64_decode } from "../codec/base64";
import { new_envelope, serde_json_value } from "./codec";
import { session_manager } from "../store/session_manager";

export interface ClipRecord {
  id: string;
  server_ts: number;
  source_device: string;
  client_ts: number;
  /** Wire: text | web_url | image | file_small | file_large */
  type: string;
  payload: string | null;
  blob_storage_key: string | null;
  pinned: boolean;
}

function as_record(v: serde_json_value): ClipRecord {
  const r = v as { [k: string]: serde_json_value };
  return {
    id: String(r["id"] ?? ""),
    server_ts: Number(r["server_ts"] ?? 0),
    source_device: String(r["source_device"] ?? ""),
    client_ts: Number(r["client_ts"] ?? 0),
    type: String(r["type"] ?? "text"),
    payload: (r["payload"] as string) ?? null,
    blob_storage_key: (r["blob_storage_key"] as string) ?? null,
    pinned: Boolean(r["pinned"]),
  };
}

/** Pulls records newer than cursor (single batch; callers loop on has_more). */
export async function sync_batch(cursor: number, limit = 100): Promise<{ records: ClipRecord[]; has_more: boolean; next_cursor: number }> {
  const reply = await session_manager.request(
    new_envelope("SYNC", Date.now(), { last_cursor: cursor, limit }),
  );
  const p = (reply.payload ?? {}) as { [k: string]: serde_json_value };
  const raw = (p["records"] as serde_json_value[]) ?? [];
  return {
    records: raw.map(as_record),
    has_more: Boolean(p["has_more"]),
    next_cursor: Number(p["next_cursor"] ?? cursor),
  };
}

export async function pin_record(record_id: string, pinned: boolean): Promise<boolean> {
  const reply = await session_manager.request(
    new_envelope("PIN", Date.now(), { record_id, pinned }),
  );
  return Boolean((reply.payload as { accepted?: boolean })["accepted"]);
}

export async function delete_record(record_id: string): Promise<boolean> {
  const reply = await session_manager.request(
    new_envelope("DELETE", Date.now(), { record_id }),
  );
  return Boolean((reply.payload as { accepted?: boolean })["accepted"]);
}

/** Downloads a blob via DOWNLOAD_FILE/FILE_CHUNK chunks (base64 on the wire). */
export async function download_blob(storage_key: string): Promise<Uint8Array> {
  const parts: Uint8Array[] = [];
  for (;;) {
    const reply = await session_manager.request(
      new_envelope("DOWNLOAD_FILE", Date.now(), { storage_key }),
      20_000,
    );
    if (reply.kind !== "FILE_CHUNK") throw new Error(`DOWNLOAD_FAIL:${reply.kind}`);
    const p = (reply.payload ?? {}) as { [k: string]: serde_json_value };
    const data = b64_decode(String(p["data_b64"] ?? ""));
    parts.push(data);
    if (Boolean(p["eof"])) break;
  }
  const total = parts.reduce((n, p) => n + p.length, 0);
  const out = new Uint8Array(total);
  let off = 0;
  for (const p of parts) {
    out.set(p, off);
    off += p.length;
  }
  return out;
}

/** Writes bytes into the user-visible sandbox; returns the wx file path. */
export function save_to_sandbox(bytes: Uint8Array, filename: string): string {
  const fs = wx.getFileSystemManager();
  const path = `${wx.env.USER_DATA_PATH}/${filename}`;
  fs.writeFileSync(path, bytes.buffer as ArrayBuffer, "binary");
  return path;
}
