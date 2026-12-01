import ActivityModel
import DesignSystem
import Foundation
import SwiftUI

public enum LiveActivityGallery {
    static let mac = MacActivity(mac: "mingos-mbp", macName: "MacBook Pro")

    /// The states to review, by name.
    public static func states(now: Date = Date()) -> [(name: String, snapshot: ActivitySnapshot)] {
        let since = { (seconds: Double) in now.timeIntervalSince1970 - seconds }
        let build = ActivityTitles.Entry(title: "Live Activity for build status", place: "live-activity")
        let wallet = ActivityTitles.Entry(title: "Wallet connect retry loop", place: "fix/wallet-retry")
        let flaky = ActivityTitles.Entry(title: "Fix the flaky timeline test", place: "zoes · fix-login")
        return [
            ("working", ActivitySnapshot(attributes: mac, state: .init(working: 2, needsYou: 0, unseen: 3,
                top: .init(slot: "a-working", status: "working", sinceUnix: since(134), answerable: false)), isStale: false, entry: build)),
            ("needs-you", ActivitySnapshot(attributes: mac, state: .init(working: 1, needsYou: 2, unseen: 3,
                top: .init(slot: "a-needs", status: "needsYou", sinceUnix: since(180), answerable: true, request: "r-needs")),
                isStale: false, entry: wallet)),
            ("needs-you-command", ActivitySnapshot(attributes: mac, state: .init(working: 1, needsYou: 2, unseen: 3,
                top: .init(slot: "a-needs", status: "needsYou", sinceUnix: since(180), verb: "Allow Bash?", subject: "pnpm add -D @wallet/mock-provider", answerable: true, request: "r-needs")),
                isStale: false, entry: wallet)),
            ("failed", ActivitySnapshot(attributes: mac, state: .init(working: 0, needsYou: 0, unseen: 2,
                top: .init(slot: "a-failed", status: "failed", sinceUnix: since(540), answerable: false)), isStale: false, entry: flaky)),
            ("all-done", ActivitySnapshot(attributes: mac, state: .init(working: 0, needsYou: 0, unseen: 3), isStale: false, entry: ActivityTitles.fallback)),
            ("stale", ActivitySnapshot(attributes: mac, state: .init(working: 2, needsYou: 0, unseen: 0,
                top: .init(slot: "a-working", status: "working", sinceUnix: since(1800), answerable: false)), isStale: true, entry: build)),
            ("codex", ActivitySnapshot(attributes: mac, state: .init(working: 1, needsYou: 0, unseen: 0,
                top: .init(slot: "a-codex", status: "working", sinceUnix: since(40), answerable: false)), isStale: false,
                entry: .init(title: "Flight map arc rendering", place: "atlas", provider: "codex"))),
        ]
    }

    @MainActor public static var scenes: [GalleryScene] {
        let all = Dictionary(uniqueKeysWithValues: states().map { ($0.name, $0.snapshot) })
        let phone = CGSize(width: 393, height: 852)
        return [
            GalleryScene("d16.1", size: phone, dark: true) { AnyView(LockScreenBoard(snapshot: all["working"]!)) },
            GalleryScene("d16.2", size: phone, dark: true) { AnyView(LockScreenBoard(snapshot: all["needs-you-command"]!)) },
            GalleryScene("d16.3", size: phone, dark: true) { AnyView(IslandBoard(states: all)) },
        ] + ["failed", "all-done", "stale"].map { name in
            GalleryScene("live-activity-\(name)", size: phone, dark: true) { AnyView(LockScreenBoard(snapshot: all[name]!)) }
        }
    }
}

@MainActor
struct LockScreenBoard: View {
    let snapshot: ActivitySnapshot

    var body: some View {
        ZStack {
            LockBackdrop()
            LockScreenActivity(snapshot)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                .background(LockScreenActivity.background, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(.white.opacity(0.08), lineWidth: Border.width))
                .padding(.horizontal, 12)
                .frame(maxHeight: .infinity, alignment: .bottom)
                .padding(.bottom, 118)
            HStack {
                corner("bolt")
                Spacer()
                corner("camera")
            }
            .padding(.horizontal, 46)
            .frame(maxHeight: .infinity, alignment: .bottom)
            .padding(.bottom, 48)
        }
        .ignoresSafeArea()
        .environment(\.colorScheme, .dark)
    }

    private func corner(_ symbol: String) -> some View {
        Image(systemName: symbol).font(.system(size: 20)).foregroundStyle(.white)
            .frame(width: 50, height: 50)
            .background(.white.opacity(0.14), in: Circle())
    }
}

@MainActor
struct IslandBoard: View {
    let states: [String: ActivitySnapshot]

    var body: some View {
        var one = states["needs-you"]!
        one.state.needsYou = 1
        return ZStack(alignment: .top) {
            Color(red: 0.067, green: 0.067, blue: 0.063)
            VStack(alignment: .leading, spacing: 22) {
                form("Compact · running") {
                    pill(width: 250) {
                        IslandRegion.compactLeading(states["working"]!)
                        Spacer()
                        IslandRegion.compactTrailing(states["working"]!)
                    }
                }
                form("Compact · needs you") {
                    pill(width: 250) {
                        IslandRegion.compactLeading(one)
                        Spacer()
                        IslandRegion.compactTrailing(one)
                    }
                }
                form("Minimal · two activities") {
                    HStack(spacing: 8) {
                        pill(width: 170) { Spacer() }
                        IslandRegion.minimal(states["codex"]!).frame(width: 37, height: 37).background(.black, in: Circle())
                    }
                }
                form("Expanded · running") {
                    IslandRegion.expanded(states["working"]!)
                        .padding(.horizontal, 20).padding(.vertical, 16)
                        .background(.black, in: RoundedRectangle(cornerRadius: 40, style: .continuous))
                }
            }
            .padding(.horizontal, Space.l)
            .padding(.top, 230)
            IslandRegion.expanded(states["needs-you-command"]!)
                .padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 16)
                .background(.black, in: RoundedRectangle(cornerRadius: 44, style: .continuous))
                .padding(.horizontal, 11)
                .padding(.top, 11)
        }
        .ignoresSafeArea()
        .environment(\.colorScheme, .dark)
    }

    private func form<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(Token.fixed(0xA8A8A2FF).color)
            content().frame(maxWidth: .infinity)
        }
    }

    private func pill<Content: View>(width: CGFloat, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 8, content: content)
            .padding(.horizontal, 10)
            .frame(width: width, height: 37)
            .background(.black, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}
