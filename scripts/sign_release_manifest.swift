#!/usr/bin/env swift
// Offline Ed25519 Release Manifest Signer & Verifier for LivePhoto Studio
// Zero third-party dependencies — uses Apple CryptoKit (macOS 14+).
//
// Usage:
//   swift scripts/sign_release_manifest.swift --keygen <private.key> <public.pub>
//   swift scripts/sign_release_manifest.swift --sign --key <private.key> --key-id <id> \
//         --version <2.5.0> --tag <v2.5.0> --dmg <path/to.dmg> [--min-macos 14.0] --out-dir <dir>
//   swift scripts/sign_release_manifest.swift --verify --pub <base64-pubkey> \
//         --manifest <release-manifest.json> --sig <release-manifest.json.sig>

import CryptoKit
import Foundation

struct SignedUpdateManifest: Codable {
    let schemaVersion: Int
    let version: String
    let tag: String
    let dmgFilename: String
    let dmgSHA256: String
    let dmgSize: Int64
    let minMacOSVersion: String
    let publishedAt: String
    let keyID: String

    enum CodingKeys: String, CodingKey {
        case schemaVersion = "schema_version"
        case version
        case tag
        case dmgFilename = "dmg_filename"
        case dmgSHA256 = "dmg_sha256"
        case dmgSize = "dmg_size"
        case minMacOSVersion = "min_macos_version"
        case publishedAt = "published_at"
        case keyID = "key_id"
    }
}

func fail(_ message: String) -> Never {
    fputs("Error: \(message)\n", stderr)
    exit(1)
}

func sha256Hex(of fileURL: URL) throws -> (hash: String, size: Int64) {
    let handle = try FileHandle(forReadingFrom: fileURL)
    defer { try? handle.close() }
    var hasher = SHA256()
    var totalSize: Int64 = 0
    while true {
        let chunk = try handle.read(upToCount: 1024 * 1024) ?? Data()
        if chunk.isEmpty { break }
        totalSize += Int64(chunk.count)
        hasher.update(data: chunk)
    }
    let hex = hasher.finalize().map { String(format: "%02x", $0) }.joined()
    return (hex, totalSize)
}

let args = Array(CommandLine.arguments.dropFirst())
guard let mode = args.first else {
    fail("Missing mode (--keygen | --sign | --verify)")
}

switch mode {
case "--keygen":
    guard args.count == 3 else {
        fail("Usage: --keygen <private-key-path> <public-key-path>")
    }
    let privURL = URL(fileURLWithPath: args[1])
    let pubURL = URL(fileURLWithPath: args[2])
    let fm = FileManager.default
    if fm.fileExists(atPath: privURL.path) {
        fail("Private key already exists (refusing to overwrite): \(privURL.path)")
    }
    try fm.createDirectory(at: privURL.deletingLastPathComponent(), withIntermediateDirectories: true)
    try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: privURL.deletingLastPathComponent().path)

    let privKey = Curve25519.Signing.PrivateKey()
    let privB64 = privKey.rawRepresentation.base64EncodedString() + "\n"
    let pubB64 = privKey.publicKey.rawRepresentation.base64EncodedString() + "\n"

    // Create private key with 0600 permissions atomically
    guard fm.createFile(atPath: privURL.path, contents: Data(privB64.utf8), attributes: [.posixPermissions: 0o600]) else {
        fail("Failed to create private key file at \(privURL.path)")
    }
    try Data(pubB64.utf8).write(to: pubURL, options: .atomic)
    try fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: pubURL.path)
    print("PUBLIC_KEY=\(pubB64.trimmingCharacters(in: .whitespacesAndNewlines))")

case "--sign":
    func opt(_ flag: String) -> String? {
        guard let idx = args.firstIndex(of: flag), idx + 1 < args.count else { return nil }
        return args[idx + 1]
    }
    guard let keyPath = opt("--key"),
          let keyID = opt("--key-id"),
          let version = opt("--version"),
          let tag = opt("--tag"),
          let dmgPath = opt("--dmg"),
          let outDirPath = opt("--out-dir") else {
        fail("Usage: --sign --key <priv.key> --key-id <id> --version <ver> --tag <vX.Y.Z> --dmg <file.dmg> [--min-macos 14.0] --out-dir <dir>")
    }
    let minMacOS = opt("--min-macos") ?? "14.0"

    let privText = try String(contentsOfFile: keyPath, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
    guard let privData = Data(base64Encoded: privText) else {
        fail("Invalid base64 private key")
    }
    let privKey = try Curve25519.Signing.PrivateKey(rawRepresentation: privData)

    let dmgURL = URL(fileURLWithPath: dmgPath)
    let (digest, size) = try sha256Hex(of: dmgURL)
    let iso = ISO8601DateFormatter()
    iso.formatOptions = [.withInternetDateTime]

    let manifest = SignedUpdateManifest(
        schemaVersion: 1,
        version: version,
        tag: tag,
        dmgFilename: dmgURL.lastPathComponent,
        dmgSHA256: digest,
        dmgSize: size,
        minMacOSVersion: minMacOS,
        publishedAt: iso.string(from: Date()),
        keyID: keyID
    )

    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    var manifestData = try encoder.encode(manifest)
    manifestData.append(0x0A) // trailing newline

    let signature = try privKey.signature(for: manifestData)
    let sigB64 = signature.base64EncodedString() + "\n"

    let outDir = URL(fileURLWithPath: outDirPath, isDirectory: true)
    try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
    let manifestURL = outDir.appendingPathComponent("release-manifest.json")
    let sigURL = outDir.appendingPathComponent("release-manifest.json.sig")

    try manifestData.write(to: manifestURL, options: .atomic)
    try Data(sigB64.utf8).write(to: sigURL, options: .atomic)

    print("Signed manifest:  \(manifestURL.path)")
    print("Signature file:   \(sigURL.path)")
    print("Key ID:           \(keyID)")
    print("DMG SHA-256:      \(digest) (\(size) bytes)")

case "--verify":
    func opt(_ flag: String) -> String? {
        guard let idx = args.firstIndex(of: flag), idx + 1 < args.count else { return nil }
        return args[idx + 1]
    }
    guard let pubB64 = opt("--pub"),
          let manifestPath = opt("--manifest"),
          let sigPath = opt("--sig") else {
        fail("Usage: --verify --pub <base64-pubkey> --manifest <release-manifest.json> --sig <release-manifest.json.sig>")
    }
    guard let pubData = Data(base64Encoded: pubB64.trimmingCharacters(in: .whitespacesAndNewlines)) else {
        fail("Invalid base64 public key")
    }
    let pubKey = try Curve25519.Signing.PublicKey(rawRepresentation: pubData)
    let manifestData = try Data(contentsOf: URL(fileURLWithPath: manifestPath))
    let sigText = try String(contentsOfFile: sigPath, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
    guard let sigData = Data(base64Encoded: sigText), sigData.count == 64 else {
        fail("Invalid Ed25519 signature encoding")
    }
    guard pubKey.isValidSignature(sigData, for: manifestData) else {
        fail("Ed25519 signature verification FAILED")
    }
    print("SIGNATURE_VALID_OK")

default:
    fail("Unknown mode: \(mode)")
}
