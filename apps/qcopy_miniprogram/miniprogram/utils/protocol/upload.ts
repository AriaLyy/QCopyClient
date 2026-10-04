/**
 * Chat-file upload (T-54): wx.chooseMessageFile → UPLOAD_CHUNK frames →
 * PUSH_CLIP{file_large, storage_key}. Mirrors hub bridge.rs ingest rules:
 * strictly ordered chunks, eof assembly, sha256 storage_key.
 */
import { b64_encode } from "../codec/base64";
import { new_envelope, serde_json_value } from "./codec";
import { session_manager } from "../store/session_manager";

/** Contract §2.3 chunk budget (base64 payload). */
const CHUNK_SIZE = 48 * 1024; // → 64KB base64

export interface UploadResult {
  storage_key: string;
  filename: string;
  size: number;
}

function read_file(path: string): Promise<ArrayBuffer> {
  return new Promise((resolve, reject) => {
    const fs = wx.getFileSystemManager();
    fs.readFile({
      filePath: path,
      success: (res) => resolve(res.data as ArrayBuffer),
      fail: (res) => reject(new Error(res.errMsg)),
    });
  });
}

/**
 * Uploads bytes in order, then announces the file to other devices.
 * Chunk framing is sequential by construction — session_manager.request
 * serializes on the single socket.
 */
export async function upload_file(path: string, filename: string, mime: string): Promise<UploadResult> {
  const buffer = await read_file(path);
  const bytes = new Uint8Array(buffer);
  const upload_id = `up-${Date.now()}-${Math.floor(Math.random() * 1e6)}`;
  const total = Math.max(1, Math.ceil(bytes.length / CHUNK_SIZE));

  for (let seq = 0; seq < total; seq++) {
    const chunk = bytes.subarray(seq * CHUNK_SIZE, Math.min((seq + 1) * CHUNK_SIZE, bytes.length));
    const eof = seq === total - 1;
    const reply = await session_manager.request(
      new_envelope("UPLOAD_CHUNK", Date.now(), {
        upload_id,
        seq,
        total,
        data_b64: b64_encode(chunk),
        eof,
        mime,
      }),
      30_000,
    );
    const p = (reply.payload ?? {}) as { [k: string]: serde_json_value };
    if (reply.kind !== "UPLOAD_ACK") {
      throw new Error(`UPLOAD_FAIL:${reply.kind}`);
    }
    if (eof) {
      const storage_key = String(p["storage_key"] ?? "");
      if (!storage_key) throw new Error("UPLOAD_FAIL:missing storage_key");
      // Announce to other devices (file_large path).
      await session_manager.request(
        new_envelope("PUSH_CLIP", Date.now(), {
          type: "file_large",
          filename,
          mime,
          size: bytes.length,
          storage_key,
          source_device: "", // hub stamps the authenticated device
          client_ts: Date.now(),
        }),
      );
      return { storage_key, filename, size: bytes.length };
    }
  }
  throw new Error("UPLOAD_FAIL:empty file");
}
