// T-50: pairing coordinate parsing.
import { describe, expect, it } from "vitest";
import { parse_pair_uri, validate_host_port } from "../miniprogram/utils/protocol/pair_uri";

describe("parse_pair_uri (contract §7)", () => {
  it("parses host/port/fp/proto", () => {
    const uri = parse_pair_uri(
      "qcopy://pair?host=192.168.1.10&port=9443&pairing_id=abc&totp_secret=JBSW&fp=aabbccddeeff0011&ttl=300&proto=v1",
    );
    expect(uri).toEqual({
      host: "192.168.1.10",
      port: 9443,
      fp16: "aabbccddeeff0011",
    });
  });

  it("rejects non-qcopy and wrong-proto payloads", () => {
    expect(parse_pair_uri("https://example.com")).toBeNull();
    expect(parse_pair_uri("qcopy://pair?host=10.0.0.1&port=9443&proto=v2")).toBeNull();
  });

  it("rejects missing or invalid port", () => {
    expect(parse_pair_uri("qcopy://pair?host=10.0.0.1")).toBeNull();
    expect(parse_pair_uri("qcopy://pair?host=10.0.0.1&port=0")).toBeNull();
    expect(parse_pair_uri("qcopy://pair?host=10.0.0.1&port=99999")).toBeNull();
  });
});

describe("validate_host_port (manual entry)", () => {
  it("accepts IPv4:port with whitespace", () => {
    expect(validate_host_port(" 192.168.1.10:9443 ")).toEqual({ host: "192.168.1.10", port: 9443 });
  });

  it("accepts bracketed IPv6", () => {
    expect(validate_host_port("[fe80::1]:9443")).toEqual({ host: "fe80::1", port: 9443 });
  });

  it("rejects hostnames (LAN path is IP-literal only)", () => {
    expect(validate_host_port("my-nas.local:9443")).toBeNull();
  });

  it("rejects bad ports", () => {
    expect(validate_host_port("10.0.0.1:0")).toBeNull();
    expect(validate_host_port("10.0.0.1:abc")).toBeNull();
    expect(validate_host_port("10.0.0.1")).toBeNull();
  });
});
