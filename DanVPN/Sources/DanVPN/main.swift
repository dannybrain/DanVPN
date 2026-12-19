import SwiftUI
import Foundation

// DanVPN — popover-only WireGuard toggle (route A: drives existing WireGuard.app config via scutil)
// Tunnel name must match the config in WireGuard.app / System Settings > VPN.

let endpointLabel = "example.com"

func shell(_ args: [String]) -> String {
    let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/sbin/scutil")
    p.arguments = args
    let pipe = Pipe(); p.standardOutput = pipe; p.standardError = pipe
    try? p.run(); p.waitUntilExit()
    return String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
}

final class VPN: ObservableObject {
    @Published var tunnel = ""
    @Published var profiles: [String] = []
    @Published var connected = false
    @Published var connecting = false
    @Published var since: Date? = nil
    @Published var publicIP = "—"
    @Published var downMbps = 0.0
    @Published var upMbps = 0.0
    @Published var rxMB = 0.0
    @Published var txMB = 0.0
    @Published var history: [(Double, Double)] = []
    @Published var stale = false
    @Published var verified = false
    private var lastRxChange = Date()
    private var timer: Timer?
    private var lastRx: UInt64 = 0, lastTx: UInt64 = 0, lastT = Date()

    init() {
        let list = shell(["--nc", "list"])
        profiles = list.split(separator: "\n").compactMap { line in
            guard let r = line.range(of: "\"") else { return nil }
            let rest = line[r.upperBound...]
            guard let e = rest.range(of: "\"") else { return nil }
            return String(rest[..<e.lowerBound])
        }
        if !profiles.contains(tunnel), let first = profiles.first { tunnel = first }
        refresh(); timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { _ in self.tick() } }

    func refresh() {
        let out = shell(["--nc", "status", tunnel])
        let first = out.split(separator: "\n").first.map(String.init) ?? ""
        let on = (first == "Connected")
        if on && !connected { since = Date(); lastRxChange = Date(); verified = false; verify() }
        if !on { since = nil; downMbps = 0; upMbps = 0; verified = false }
        connected = on; connecting = (first == "Connecting")
    }
    func toggle() {
        if connected { _ = shell(["--nc", "stop", tunnel]) }
        else { connecting = true; stale = false; _ = shell(["--nc", "start", tunnel]) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.refresh() }
    }
    func verify() {
        // WireGuard is stateless: interface up != handshake. Ping tunnel gateway.
        DispatchQueue.global().async {
            for _ in 0..<5 {
                let p = Process(); p.executableURL = URL(fileURLWithPath: "/sbin/ping")
                p.arguments = ["-c", "1", "-W", "1500", "10.1.0.1"]
                p.standardOutput = Pipe(); p.standardError = Pipe()
                try? p.run(); p.waitUntilExit()
                if p.terminationStatus == 0 {
                    DispatchQueue.main.async { self.verified = true; self.stale = false; self.fetchIP() }
                    return
                }
                Thread.sleep(forTimeInterval: 1)
            }
            DispatchQueue.main.async {
                if self.connected && !self.verified {
                    self.stale = true
                    // Deactivate properly back to stage 0; user clicks Connect to retry.
                    _ = shell(["--nc", "stop", self.tunnel])
                }
            }
        }
    }
    func retry() {
        _ = shell(["--nc", "stop", tunnel]); stale = false; verified = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            _ = shell(["--nc", "start", self.tunnel]); self.refresh()
        }
    }
    func fetchIP() {
        URLSession.shared.dataTask(with: URL(string: "https://api.ipify.org")!) { d, _, _ in
            if let d, let s = String(data: d, encoding: .utf8) {
                DispatchQueue.main.async { self.publicIP = s }
            }
        }.resume()
    }
    // Interface byte counters via netstat (utun interfaces); delta -> Mbps
    func counters() -> (UInt64, UInt64) {
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/sbin/netstat")
        p.arguments = ["-ibn"]
        let pipe = Pipe(); p.standardOutput = pipe
        try? p.run(); p.waitUntilExit()
        let out = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        var rx: UInt64 = 0, tx: UInt64 = 0
        for line in out.split(separator: "\n") where line.hasPrefix("utun") {
            let f = line.split(separator: " ").map(String.init)
            if f.count > 9, let r = UInt64(f[6]), let t = UInt64(f[9]) { rx += r; tx += t }
        }
        return (rx, tx)
    }
    func tick() {
        refresh()
        guard connected else { return }
        let (rx, tx) = counters(); let now = Date()
        let dt = now.timeIntervalSince(lastT)
        if lastRx > 0, dt > 0, rx >= lastRx, tx >= lastTx {
            downMbps = Double(rx - lastRx) * 8 / dt / 1_000_000
            upMbps = Double(tx - lastTx) * 8 / dt / 1_000_000
            history.append((downMbps, upMbps)); if history.count > 40 { history.removeFirst() }
        }
        if rx != lastRx { lastRxChange = Date() }
        stale = connected && Date().timeIntervalSince(lastRxChange) > 180
        if connected && verified && !stale && Int(Date().timeIntervalSince(since ?? Date())) % 30 == 0 { verify() }
        rxMB = Double(rx) / 1_000_000; txMB = Double(tx) / 1_000_000
        lastRx = rx; lastTx = tx; lastT = now
    }
    var elapsed: String {
        guard let s = since else { return "" }
        let t = Int(Date().timeIntervalSince(s))
        return String(format: "%dh %02dm %02ds", t/3600, (t%3600)/60, t%60)
    }
}

struct Graph: View {
    var data: [(Double, Double)]; var live: Bool
    var body: some View {
        Canvas { ctx, size in
            if !live || data.count < 2 {
                var p = Path(); p.move(to: CGPoint(x: 0, y: size.height - 6))
                p.addLine(to: CGPoint(x: size.width, y: size.height - 6))
                ctx.stroke(p, with: .color(.gray.opacity(0.4)), style: StrokeStyle(lineWidth: 2, dash: [4, 4]))
                return
            }
            let maxV = max(data.map { max($0.0, $0.1) }.max() ?? 1, 1)
            for (idx, color) in [(0, Color.green), (1, Color.blue)] {
                var p = Path()
                for (i, v) in data.enumerated() {
                    let x = size.width * Double(i) / Double(max(data.count - 1, 1))
                    let y = size.height - (idx == 0 ? v.0 : v.1) / maxV * (size.height - 6) - 3
                    i == 0 ? p.move(to: CGPoint(x: x, y: y)) : p.addLine(to: CGPoint(x: x, y: y))
                }
                ctx.stroke(p, with: .color(color), lineWidth: 2)
            }
        }.frame(height: 52)
    }
}

struct StateRow: View {
    var label: String; var stage: Int  // 0 pending 1 active 2 ok 3 failed
    @State var blink = false
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: stage == 2 ? "checkmark.circle.fill" : stage == 3 ? "xmark.circle.fill" : "circle.fill")
                .foregroundStyle(stage == 2 ? .green : stage == 3 ? .orange : stage == 1 ? .blue : .secondary)
                .opacity(stage == 1 ? (blink ? 0.25 : 1) : 1)
                .animation(stage == 1 ? .easeInOut(duration: 0.5).repeatForever(autoreverses: true) : .default, value: blink)
                .onAppear { blink = true }
            Text(label).foregroundStyle(stage == 0 ? .secondary : .primary)
        }
    }
}
struct Popover: View {
    @ObservedObject var vpn: VPN
    @State var blink = false
    var ringColor: Color {
        if vpn.stale && !vpn.connected { return .orange }
        if !vpn.connected { return .gray.opacity(0.5) }
        if vpn.stale { return .orange }
        if vpn.verified { return .green }
        return .blue
    }
    var body: some View {
        VStack(spacing: 0) {
            HStack { Text("DANVPN").font(.caption).tracking(2).foregroundStyle(.secondary); Spacer() }
            Button(action: vpn.toggle) {
                ZStack {
                    Circle().stroke(ringColor, lineWidth: 3)
                        .frame(width: 104, height: 104)
                        .shadow(color: ringColor.opacity(vpn.verified ? 0.55 : 0.25), radius: 18)
                        .opacity(vpn.connected && !vpn.verified && !vpn.stale ? (blink ? 0.35 : 1) : 1)
                        .animation(.easeInOut(duration: 0.6).repeatForever(autoreverses: true), value: blink)
                        .onAppear { blink = true }
                    Text("🇫🇷").font(.system(size: 40))
                        .saturation(vpn.verified ? 1 : 0.3).opacity(vpn.verified ? 1 : 0.75)
                }
            }.buttonStyle(.plain).padding(.vertical, 16)
            Text("France").font(.title2.bold())
            Text(vpn.stale && !vpn.connected ? "Handshake failed — tunnel deactivated" : !vpn.connected ? "Not connected" : vpn.stale ? "No handshake — check endpoint" : !vpn.verified ? "Connecting… verifying handshake" : "Secured · \(vpn.elapsed)")
                .foregroundStyle(vpn.stale ? .orange : vpn.verified ? .green : Color(red: 0.62, green: 0.72, blue: 0.9))
                .fontWeight(.semibold)
            Text(vpn.connected ? "\(vpn.publicIP) · \(endpointLabel)" : "United States")
                .font(.caption).foregroundStyle(.secondary).padding(.top, 2)
            VStack(alignment: .leading, spacing: 4) {
                StateRow(label: "Tunnel interface", stage: vpn.connected ? 2 : 0)
                StateRow(label: "Handshake verified (ping 10.1.0.1)", stage: vpn.verified ? 2 : vpn.stale ? 3 : vpn.connected ? 1 : 0)
                StateRow(label: "Traffic flowing", stage: vpn.verified && !vpn.stale ? 2 : vpn.stale ? 3 : vpn.verified ? 1 : 0)
                StateRow(label: "Public IP via tunnel", stage: vpn.verified && vpn.publicIP != "—" ? 2 : vpn.stale ? 3 : vpn.verified ? 1 : 0)
            }.font(.caption).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 14)
            VStack(spacing: 6) {
                HStack {
                    Text(vpn.connected ? String(format: "↓ %.1f Mbps", vpn.downMbps) : "↓ — Mbps").foregroundStyle(.green)
                    Spacer()
                    Text(vpn.connected ? String(format: "↑ %.1f Mbps", vpn.upMbps) : "↑ — Mbps").foregroundStyle(.blue)
                }.font(.callout)
                Graph(data: vpn.history, live: vpn.connected)
                HStack {
                    Text(String(format: "↓ %.0f MB", vpn.rxMB)); Spacer()
                    Text(String(format: "↑ %.0f MB", vpn.txMB))
                }.font(.caption2).foregroundStyle(.secondary)
            }
            .padding(12).background(.white.opacity(0.06)).clipShape(RoundedRectangle(cornerRadius: 14))
            .padding(.top, 18)
            if vpn.stale {
                Text("⚠️ No traffic for 3+ min — tunnel may be dead. Disconnect to restore local connection.")
                    .font(.caption).foregroundStyle(.orange).multilineTextAlignment(.center).padding(.top, 12)
            }
            Button(action: vpn.toggle) {
                HStack { Image(systemName: "power"); Text(vpn.connected ? "Disconnect" : "Connect").fontWeight(.semibold) }
                    .frame(maxWidth: .infinity).padding(.vertical, 12)
                    .background(vpn.connected ? Color.white.opacity(0.12) : Color.green.opacity(0.85))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
            }.buttonStyle(.plain).padding(.top, 16)
            HStack {
                Menu(vpn.tunnel) {
                    ForEach(vpn.profiles, id: \.self) { name in
                        Button(name) { vpn.tunnel = name; vpn.refresh() }
                    }
                }.menuStyle(.borderlessButton).fixedSize()
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }.buttonStyle(.plain).foregroundStyle(.secondary)
            }.padding(.top, 12)
        }
        .padding(20).frame(width: 320)
        .background(LinearGradient(colors: [Color(red: 0.09, green: 0.15, blue: 0.25),
                                           Color(red: 0.04, green: 0.07, blue: 0.13)],
                                   startPoint: .top, endPoint: .bottom))
        .foregroundStyle(.white)
    }
}

@main
struct DanVPNApp: App {
    @StateObject var vpn = VPN()
    var body: some Scene {
        MenuBarExtra {
            Popover(vpn: vpn)
        } label: {
            // Shield (option B), state-aware like Nord/WireGuard menu icons:
            // filled + green dot when connected, outline when not.
            ZStack {
                Image(systemName: vpn.connected ? "shield.fill" : "shield")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(vpn.stale ? Color.orange : vpn.connected ? Color.green : Color.primary)
                Image(systemName: "house.fill")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(vpn.connected ? Color.black : Color.primary)
                    .offset(y: 1)
            }
        }.menuBarExtraStyle(.window)
    }
}
