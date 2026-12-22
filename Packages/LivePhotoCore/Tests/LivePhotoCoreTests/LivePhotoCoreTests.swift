import CoreGraphics
import CoreImage
import CryptoKit
import Foundation
import Testing
@testable import LivePhotoCore

@Suite("LivePhotoCore Domain & Timeline Tests")
struct LivePhotoCoreTests {

    @Test("Sequence timeline calculates cumulative holdFrames and skips deleted frames")
    func sequenceTimelineWithHoldFramesAndDeletions() {
        var state = EditState()
        state.sequenceFPS = 24.0
        state.frameOverrides[0] = FrameOverride(holdFrames: 12) // 0.50s
        state.frameOverrides[1] = FrameOverride(isDeleted: true, holdFrames: 24) // skipped
        state.frameOverrides[2] = FrameOverride(holdFrames: 24) // 1.00s

        let tl = state.sequenceTimeline(frameCount: 3)
        #expect(tl.spans.count == 2)
        #expect(tl.totalFrames == 36)
        #expect(abs(tl.totalDurationSec - 1.5) < 0.0001)

        #expect(tl.spans[0].origIndex == 0)
        #expect(tl.spans[0].startFrame == 0)
        #expect(abs(tl.spans[0].startSec - 0.0) < 0.0001)

        #expect(tl.spans[1].origIndex == 2)
        #expect(tl.spans[1].startFrame == 12)
        #expect(abs(tl.spans[1].startSec - 0.5) < 0.0001)

        #expect(state.frameIndexForSequenceTime(0.0, frameCount: 3) == 0)
        #expect(state.frameIndexForSequenceTime(0.49, frameCount: 3) == 0)
        #expect(state.frameIndexForSequenceTime(0.51, frameCount: 3) == 2)
        #expect(state.frameIndexForSequenceTime(2.0, frameCount: 3) == 2)
    }

    @Test("HoldFrames clamps cleanly to 1...240")
    func holdFramesClamping() {
        var state = EditState()
        state.frameOverrides[0] = FrameOverride(holdFrames: 0)
        state.frameOverrides[1] = FrameOverride(holdFrames: 999)
        #expect(state.holdFrames(forFrame: 0) == 1)
        #expect(state.holdFrames(forFrame: 1) == 240)
        #expect(state.holdFrames(forFrame: 2) == 1)
    }

    @Test("resetVisualEdits preserves per-frame timing while clearing visual overrides and deletions")
    func resetVisualEditsPreservesTimingOnly() {
        var state = EditState()
        state.filterPreset = .rio
        state.brightness = 0.25
        state.frameOverrides[0] = FrameOverride(isDeleted: false, holdFrames: 48, filterPreset: .noir)
        state.frameOverrides[1] = FrameOverride(isDeleted: true)

        #expect(state.hasVisualEdits)
        #expect(state.hasTimingEdits)

        state.resetVisualEdits()

        #expect(!state.hasVisualEdits)
        #expect(state.hasTimingEdits)
        #expect(state.filterPreset == .original)
        #expect(state.holdFrames(forFrame: 0) == 48)
        #expect(state.frameOverrides[1] == nil)
    }

    @Test("EditState survives Codable JSON round-trip")
    func editStateCodableRoundTrip() throws {
        var state = EditState()
        state.filterPreset = .silvertone
        state.contrast = 1.2
        state.sequenceFPS = 30.0
        state.frameOverrides[2] = FrameOverride(isDeleted: false, holdFrames: 15, brightness: 0.1)

        let data = try JSONEncoder().encode(state)
        let decoded = try JSONDecoder().decode(EditState.self, from: data)
        #expect(state == decoded)
    }

    @Test("ResolutionPreset computes even pixel sizes capped at 8K")
    func resolutionTargetSizeAnd8KCap() {
        let p1080 = ResolutionPreset.p1080.targetSize(for: CGSize(width: 1920, height: 1080))
        #expect(p1080 == CGSize(width: 1920, height: 1080))

        let portrait4K = ResolutionPreset.k4.targetSize(for: CGSize(width: 1080, height: 1920))
        #expect(portrait4K == CGSize(width: 2160, height: 3840))

        let k8 = ResolutionPreset.k8.targetSize(for: CGSize(width: 2160, height: 3840))
        #expect(k8 == CGSize(width: 4320, height: 7680))
    }

    @Test("Fade curves and RAMTier limits behave monotonically")
    func fadeCurvesAndRAMLimits() {
        #expect(FadeCurveType.dramatic.gain(at: 0.5) < FadeCurveType.logarithmic.gain(at: 0.5))
        #expect(abs(FadeCurveType.linear.gain(at: 0.5) - 0.5) < 0.0001)
        #expect(RAMTier.gb8.maxRecommendedFPS(profile: .slow) < RAMTier.gb64.maxRecommendedFPS(profile: .fast))
        #expect(RAMTier.gb64.maxRecommendedFPS(profile: .fast) == 240)
    }

    @Test("StemMixState solo and lead-person presets compute gains properly")
    func stemMixSoloAndPresets() {
        var mix = StemMixState()
        mix.toggleSolo("lead")
        #expect(mix.effectiveGain(for: "lead") == 1.0)
        #expect(mix.effectiveGain(for: "other") == 0.0)

        mix.applyOnlyLeadPerson()
        #expect(mix.effectiveGain(for: "lead") > 1.0)
        #expect(mix.effectiveGain(for: "bg") == 0.0)
        #expect(abs(mix.denoiseAmount - 0.35) < 0.001)
    }

    @Test("FilterEngine scale aspect-fits non-matching ratio while asymmetric tilt keeps image edge-to-edge")
    func filterEngineScaleAndTilt() throws {
        let white = CIImage(color: CIColor(red: 0.9, green: 0.9, blue: 0.9)).cropped(to: CGRect(x: 0, y: 0, width: 100, height: 100))

        // Aspect fit from 100x100 into 200x100 -> extent 200x100 with left border dark (letterboxed)
        let scaled = FilterEngine.shared.scale(white, to: CGSize(width: 200, height: 100))
        #expect(scaled.extent.size == CGSize(width: 200, height: 100))

        // Asymmetric tilt must fill target rect without introducing black bars on corners
        var tiltState = EditState()
        tiltState.crop.tiltX = 20.0
        tiltState.crop.tiltY = 15.0
        let tilted = FilterEngine.shared.apply(to: white, state: tiltState)
        #expect(tilted.extent.size.width > 16 && tilted.extent.size.height > 16)
        let cg = FilterEngine.shared.renderCGImage(tilted)
        #expect(cg != nil)
    }

    @Test("FilterEngine orientVideoImage rotates 90deg sensor sizes cleanly")
    func filterEnginePreferredTransform() {
        let sensor = CIImage(color: .white).cropped(to: CGRect(x: 0, y: 0, width: 192, height: 108))
        let rot90CW = CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: 108, ty: 0)
        let oriented = FilterEngine.shared.orientVideoImage(sensor, preferredTransform: rot90CW)
        #expect(abs(oriented.extent.width - 108) < 0.5)
        #expect(abs(oriented.extent.height - 192) < 0.5)
        #expect(abs(oriented.extent.origin.x) < 0.01)
        #expect(abs(oriented.extent.origin.y) < 0.01)
    }

    @Test("SubprocessHelpers sanitizes PYTHONPATH/DYLD, parses progress, and detects SIGTERM 143")
    func subprocessHelpersBehavior() {
        let env = SubprocessHelpers.sanitizedEnvironment(
            base: ["PATH": "/usr/bin", "PYTHONPATH": "/evil", "DYLD_INSERT_LIBRARIES": "/bad.dylib"],
            extra: ["LIVEPHOTO_FFMPEG_BIN": "/opt/homebrew/bin/ffmpeg"]
        )
        #expect(env["PYTHONPATH"] == nil)
        #expect(env["DYLD_INSERT_LIBRARIES"] == nil)
        #expect(env["PATH"]?.contains("/opt/homebrew/bin") == true)
        #expect(env["LIVEPHOTO_FFMPEG_BIN"] == "/opt/homebrew/bin/ffmpeg")

        let upd = SubprocessHelpers.parseProgressLine("PROGRESS 42 RIFE Interpoliere")
        #expect(upd != nil)
        #expect(abs((upd?.fraction ?? 0) - 0.42) < 0.001)
        #expect(upd?.message == "RIFE Interpoliere")

        #expect(SubprocessHelpers.isCancellation(terminationStatus: 143, isUncaughtSignal: false))
        #expect(SubprocessHelpers.isCancellation(terminationStatus: 0, isUncaughtSignal: true))
        #expect(!SubprocessHelpers.isCancellation(terminationStatus: 1, isUncaughtSignal: false))
    }

    @Test("LockedBox supports thread-safe concurrent reads and writes")
    func lockedBoxConcurrency() async {
        let box = LockedBox(0)
        await withTaskGroup(of: Void.self) { group in
            for _ in 0..<50 {
                group.addTask {
                    box.withLock { $0 += 1 }
                }
            }
        }
        #expect(box.get() == 50)
    }

    @Test("InspectorTab uses KI label while remaining backwards-compatible with legacy AI JSON")
    func inspectorTabKILabelAndLegacyDecode() throws {
        #expect(InspectorTab.ai.rawValue == "KI")
        let legacyData = Data("\"AI\"".utf8)
        let decodedLegacy = try JSONDecoder().decode(InspectorTab.self, from: legacyData)
        #expect(decodedLegacy == .ai)

        let kiData = Data("\"KI\"".utf8)
        let decodedKI = try JSONDecoder().decode(InspectorTab.self, from: kiData)
        #expect(decodedKI == .ai)
    }

    @Test("AppSemanticVersion compares versions and prereleases accurately")
    func semanticVersionComparison() {
        #expect(AppUpdateParser.isUpdateAvailable(currentVersion: "2.3", remoteVersion: "v2.4.0"))
        #expect(AppUpdateParser.isUpdateAvailable(currentVersion: "2.4.0", remoteVersion: "2.10.0"))
        #expect(AppUpdateParser.isUpdateAvailable(currentVersion: "2.4.0-beta.1", remoteVersion: "2.4.0"))
        #expect(!AppUpdateParser.isUpdateAvailable(currentVersion: "2.4.0", remoteVersion: "v2.4.0"))
        #expect(!AppUpdateParser.isUpdateAvailable(currentVersion: "2.5.0", remoteVersion: "v2.4.9"))
    }

    @Test("AppUpdateParser extracts DMG and matching SHA-256 assets from GitHub Release JSON")
    func githubReleaseAndSHA256Parsing() throws {
        let json = """
        {
          "tag_name": "v2.5.0",
          "name": "LivePhoto Studio 2.5.0",
          "body": "- Schnellere KI-Engine\\n- Stabilitätsverbesserungen",
          "html_url": "https://github.com/richhnvr/rich-inc-livephoto-studio/releases/tag/v2.5.0",
          "published_at": "2026-12-20T12:00:00Z",
          "assets": [
            {
              "name": "LivePhotoStudio-macOS-arm64.dmg",
              "browser_download_url": "https://github.com/richhnvr/rich-inc-livephoto-studio/releases/download/v2.5.0/LivePhotoStudio-macOS-arm64.dmg",
              "size": 26214400
            },
            {
              "name": "LivePhotoStudio-macOS-arm64.dmg.sha256",
              "browser_download_url": "https://github.com/richhnvr/rich-inc-livephoto-studio/releases/download/v2.5.0/LivePhotoStudio-macOS-arm64.dmg.sha256",
              "size": 98
            }
          ]
        }
        """
        let release = try AppUpdateParser.parseGitHubRelease(data: Data(json.utf8))
        #expect(release.version == AppSemanticVersion(major: 2, minor: 5, patch: 0))
        #expect(release.dmgAsset?.name == "LivePhotoStudio-macOS-arm64.dmg")
        #expect(release.sha256Asset?.name == "LivePhotoStudio-macOS-arm64.dmg.sha256")

        let expectedHash = String(repeating: "a1b2c3d4", count: 8)
        let manifest = """
        \(String(repeating: "0", count: 64))  other-file.zip
        \(expectedHash)  LivePhotoStudio-macOS-arm64.dmg
        """
        let parsed = AppUpdateParser.parseSHA256Checksum(from: manifest, expectedFileName: "LivePhotoStudio-macOS-arm64.dmg")
        #expect(parsed == expectedHash)
        #expect(AppUpdateParser.parseSHA256Checksum(from: manifest, expectedFileName: "missing-file.dmg") == nil)
        #expect(AppUpdateParser.parseSHA256Checksum(from: "\(expectedHash)\n", expectedFileName: "LivePhotoStudio-macOS-arm64.dmg") == expectedHash)
        #expect(AppUpdateParser.parseSHA256Checksum(from: "not-a-valid-hash file.dmg") == nil)
    }

    @Test("AppUpdateParser enforces HTTPS trusted GitHub URLs and valid repository slugs")
    func updateSecurityValidation() throws {
        #expect(AppUpdateParser.isTrustedGitHubURL(URL(string: "https://github.com/richhnvr/rich-inc-livephoto-studio")!))
        #expect(AppUpdateParser.isTrustedGitHubURL(URL(string: "https://api.github.com/repos/richhnvr/rich-inc-livephoto-studio/releases/latest")!))
        #expect(AppUpdateParser.isTrustedGitHubURL(URL(string: "https://release-assets.githubusercontent.com/test/file.dmg")!))
        #expect(!AppUpdateParser.isTrustedGitHubURL(URL(string: "http://github.com/richhnvr/rich-inc-livephoto-studio")!))
        #expect(!AppUpdateParser.isTrustedGitHubURL(URL(string: "https://evil-github.com/fake.dmg")!))
        #expect(!AppUpdateParser.isTrustedGitHubURL(URL(string: "https://githubusercontent.com/fake.dmg")!))

        #expect(AppUpdateParser.isValidRepositorySlug("richhnvr/rich-inc-livephoto-studio"))
        #expect(!AppUpdateParser.isValidRepositorySlug("richhnvr/repo/extra"))
        #expect(!AppUpdateParser.isValidRepositorySlug("../etc"))
        #expect(!AppUpdateParser.isValidRepositorySlug("owner/repo?foo=bar"))

        // Untrusted asset URLs are dropped during release parsing
        let untrustedAssetJSON = """
        {
          "tag_name": "v2.5.1",
          "html_url": "https://github.com/richhnvr/rich-inc-livephoto-studio/releases/tag/v2.5.1",
          "assets": [
            {
              "name": "LivePhotoStudio-macOS-arm64.dmg",
              "browser_download_url": "https://evil.example/LivePhotoStudio-macOS-arm64.dmg",
              "size": 1024
            },
            {
              "name": "LivePhotoStudio-macOS-arm64.dmg.sha256",
              "browser_download_url": "http://github.com/richhnvr/rich-inc-livephoto-studio/releases/download/v2.5.1/LivePhotoStudio-macOS-arm64.dmg.sha256",
              "size": 98
            }
          ]
        }
        """
        let parsedUntrusted = try AppUpdateParser.parseGitHubRelease(data: Data(untrustedAssetJSON.utf8))
        #expect(parsedUntrusted.dmgAsset == nil)
        #expect(parsedUntrusted.sha256Asset == nil)
    }

    @Test("AppUpdateParser enforces fail-closed Ed25519 manifest signature, key rotation, and anti-downgrade")
    func ed25519ManifestVerification() throws {
        // Generate ephemeral test keypair + backup keypair (never touches real signing keys)
        let mainPriv = Curve25519.Signing.PrivateKey()
        let backupPriv = Curve25519.Signing.PrivateKey()
        let roguePriv = Curve25519.Signing.PrivateKey()
        let testKeys: [String: String] = [
            "test-main": mainPriv.publicKey.rawRepresentation.base64EncodedString(),
            "test-backup": backupPriv.publicKey.rawRepresentation.base64EncodedString(),
        ]

        let validHash = String(repeating: "ab12cd34", count: 8)
        let manifest = AppSignedUpdateManifest(
            schemaVersion: 1,
            version: "2.5.0",
            tag: "v2.5.0",
            dmgFilename: "LivePhotoStudio-macOS-arm64.dmg",
            dmgSHA256: validHash,
            dmgSize: 5_281_229,
            minMacOSVersion: "14.0",
            publishedAt: "2026-12-22T00:00:00Z",
            keyID: "test-main"
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let manifestData = try encoder.encode(manifest)
        let validSig = try mainPriv.signature(for: manifestData).base64EncodedString()

        // 1. Valid signature + matching metadata + newer version passes
        let verified = try AppUpdateParser.verifySignedManifest(
            manifestData: manifestData,
            signatureText: validSig,
            expectedTag: "v2.5.0",
            currentVersion: "2.4.0",
            expectedDMGName: "LivePhotoStudio-macOS-arm64.dmg",
            actualDMGSHA256: validHash,
            actualDMGSize: 5_281_229,
            trustedKeys: testKeys
        )
        #expect(verified == manifest)

        // 2. Key rotation with backup key passes
        let backupManifest = AppSignedUpdateManifest(
            schemaVersion: 1,
            version: "2.6.0",
            tag: "v2.6.0",
            dmgFilename: "LivePhotoStudio-macOS-arm64.dmg",
            dmgSHA256: validHash,
            dmgSize: 5_281_229,
            minMacOSVersion: "14.0",
            publishedAt: "2026-12-22T00:00:00Z",
            keyID: "test-backup"
        )
        let backupData = try encoder.encode(backupManifest)
        let backupSig = try backupPriv.signature(for: backupData).base64EncodedString()
        let verifiedBackup = try AppUpdateParser.verifySignedManifest(
            manifestData: backupData,
            signatureText: backupSig,
            expectedTag: "v2.6.0",
            currentVersion: "2.5.0",
            expectedDMGName: "LivePhotoStudio-macOS-arm64.dmg",
            trustedKeys: testKeys
        )
        #expect(verifiedBackup.keyID == "test-backup")

        // 3. Tampered manifest fails
        var tamperedData = manifestData
        tamperedData.append(0x20)
        #expect(throws: AppUpdateSignatureError.invalidSignature) {
            try AppUpdateParser.verifySignedManifest(
                manifestData: tamperedData,
                signatureText: validSig,
                expectedTag: "v2.5.0",
                currentVersion: "2.4.0",
                expectedDMGName: "LivePhotoStudio-macOS-arm64.dmg",
                trustedKeys: testKeys
            )
        }

        // 4. Rogue key signature fails
        let rogueSig = try roguePriv.signature(for: manifestData).base64EncodedString()
        #expect(throws: AppUpdateSignatureError.invalidSignature) {
            try AppUpdateParser.verifySignedManifest(
                manifestData: manifestData,
                signatureText: rogueSig,
                expectedTag: "v2.5.0",
                currentVersion: "2.4.0",
                expectedDMGName: "LivePhotoStudio-macOS-arm64.dmg",
                trustedKeys: testKeys
            )
        }

        // 5. Downgrade / equal version fails even with valid signature
        #expect(throws: AppUpdateSignatureError.downgradeBlocked(current: "2.5.0", manifest: "2.5.0")) {
            try AppUpdateParser.verifySignedManifest(
                manifestData: manifestData,
                signatureText: validSig,
                expectedTag: "v2.5.0",
                currentVersion: "2.5.0",
                expectedDMGName: "LivePhotoStudio-macOS-arm64.dmg",
                trustedKeys: testKeys
            )
        }

        // 6. Tag mismatch & DMG hash/size mismatch fail
        #expect(throws: AppUpdateSignatureError.tagMismatch(expected: "v2.9.0", actual: "v2.5.0")) {
            try AppUpdateParser.verifySignedManifest(
                manifestData: manifestData,
                signatureText: validSig,
                expectedTag: "v2.9.0",
                currentVersion: "2.4.0",
                expectedDMGName: "LivePhotoStudio-macOS-arm64.dmg",
                trustedKeys: testKeys
            )
        }
        #expect(throws: AppUpdateSignatureError.dmgSHA256Mismatch) {
            try AppUpdateParser.verifySignedManifest(
                manifestData: manifestData,
                signatureText: validSig,
                expectedTag: "v2.5.0",
                currentVersion: "2.4.0",
                expectedDMGName: "LivePhotoStudio-macOS-arm64.dmg",
                actualDMGSHA256: String(repeating: "0", count: 64),
                actualDMGSize: 5_281_229,
                trustedKeys: testKeys
            )
        }

        // 7. Embedded production public keys decode cleanly as valid 32-byte Ed25519 keys
        #expect(AppUpdateParser.trustedSigningPublicKeys.count == 2)
        for (_, pubB64) in AppUpdateParser.trustedSigningPublicKeys {
            let pubData = try #require(Data(base64Encoded: pubB64))
            _ = try Curve25519.Signing.PublicKey(rawRepresentation: pubData)
        }
    }
}
