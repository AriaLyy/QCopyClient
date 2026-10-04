/**
 * qcopy://pair URI parser (T-50, contract §7).
 *
 * QR shape: qcopy://pair?host=<ip>&port=<port>&pairing_id=&totp_secret=&fp=<hex16>&ttl=&proto=v1
 * The mini program only needs host/port (+fp when present); pairing_id /
 * totp_secret belong to the SPAKE2 path which LAN clients replace with the
 * pairing-code flow.
 */
import { serde_json_value } from "./codec";

export interface PairUri {
  host: string;
  port: number;
  fp16: string;
}

export function parse_pair_uri(raw: string): PairUri | null {
  if (!raw.startsWith("qcopy://pair?")) return null;
  const query = raw.slice("qcopy://pair?".length);
  const params: { [k: string]: string } = {};
  for (const part of query.split("&")) {
    const eq = part.indexOf("=");
    if (eq <= 0) continue;
    params[decodeURIComponent(part.slice(0, eq))] = decodeURIComponent(part.slice(eq + 1));
  }
  const host = params["host"];
  const port = Number(params["port"]);
  if (!host || !Number.isInteger(port) || port <= 0 || port > 65535) return null;
  if (params["proto"] && params["proto"] !== "v1") return null;
  return { host, port, fp16: params["fp"] ?? "" };
}

/** IPv4/IPv6-literal + port validation for manual entry. */
export function validate_host_port(text: string): { host: string; port: number } | null {
  const trimmed = text.trim();
  const lastColon = trimmed.lastIndexOf(":");
  if (lastColon <= 0) return null;
  const host = trimmed.slice(0, lastColon).replace(/^\[|\]$/g, "");
  const port = Number(trimmed.slice(lastColon + 1));
  if (!host || !Number.isInteger(port) || port <= 0 || port > 65535) return null;
  if (!/^[0-9a-fA-F.:]+$/.test(host)) return null; // IP literal only (no DNS on LAN path)
  return { host, port };
}

/** mDNS service result → hub coordinates (Android only; iOS lacks mDNS). */
export function mdns_to_coords(service: { serviceType?: string; serviceName?: string; ip?: string; port?: number }): { host: string; port: number } | null {
  if (!service.ip || !service.port) return null;
  return { host: service.ip, port: service.port };
}

/** Tag used by page code to decide whether to show the mDNS section. */
export function mdns_supported(): boolean {
  const sys = wx.getSystemInfoSync();
  return sys.platform === "android" || sys.platform === "devtools";
}

export type { serde_json_value };
