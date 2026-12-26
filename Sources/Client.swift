import CryptoKit
import Foundation
import Network
import Security
import UIKit

enum Msg: UInt8 { case auth = 1, authOk, cmd, text, frame, input, file }

private final class Box: @unchecked Sendable { var value = "" }

final class Client: ObservableObject {
    @Published var log = "LocalPod. Connect to your PC.\n"
    @Published var connected = false
    @Published var screen: UIImage?
    @Published var control = false
    @Published var files: [URL] = []
    @Published var newFingerprint: String?

    private var conn: NWConnection?
    private var pinger: Timer?
    private var quality = UserDefaults.standard.string(forKey: "quality") ?? "mid"
    private var login: (host: String, port: String, password: String)?
    private var pending: (host: String, port: String, password: String)?
    private var resumeControl = false
    private var leftAt: Date?
    private var task = UIBackgroundTaskIdentifier.invalid

    @MainActor func background() {
        leftAt = Date()
        task = UIApplication.shared.beginBackgroundTask { [weak self] in self?.endTask() }
    }

    @MainActor func foreground() {
        endTask()
        let away = leftAt.map { Date().timeIntervalSince($0) } ?? 0
        leftAt = nil
        if away > 25 || !connected { reconnect() }
    }

    @MainActor private func endTask() {
        guard task != .invalid else { return }
        UIApplication.shared.endBackgroundTask(task)
        task = .invalid
    }

    private func reconnect() {
        guard let l = login else { return }
        if control { resumeControl = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            self?.connect(host: l.host, port: l.port, password: l.password)
        }
    }

    func connect(host: String, port: String, password: String) {
        disconnect()
        guard let p = NWEndpoint.Port(port), !host.isEmpty else { return append("Check the address and port\n") }
        pending = (host, port, password)
        let pinKey = "pin:\(host):\(port)"
        let tls = NWProtocolTLS.Options()
        let box = Box()
        sec_protocol_options_set_verify_block(tls.securityProtocolOptions, { _, trustRef, done in
            let trust = sec_trust_copy_ref(trustRef).takeRetainedValue()
            guard let cert = (SecTrustCopyCertificateChain(trust) as? [SecCertificate])?.first else { return done(false) }
            box.value = SHA256.hash(data: SecCertificateCopyData(cert) as Data)
                .map { String(format: "%02X", $0) }.joined()
            done(box.value == UserDefaults.standard.string(forKey: pinKey))
        }, .main)

        let c = NWConnection(host: NWEndpoint.Host(host), port: p, using: NWParameters(tls: tls))
        conn = c
        c.stateUpdateHandler = { [weak self] state in
            guard let self, self.conn === c else { return }
            switch state {
            case .ready:
                self.send(.auth, password)
                self.receive(c)
            case .waiting(let e), .failed(let e):
                let seen = box.value
                let saved = UserDefaults.standard.string(forKey: pinKey)
                self.disconnect()
                if !seen.isEmpty && saved == nil {
                    self.newFingerprint = seen
                } else if !seen.isEmpty && seen != saved {
                    self.append("WARNING: the PC certificate has changed! Password was not sent.\nIf you reset the PC certificate yourself, type ff\n")
                } else {
                    self.append("Connection failed: \(e.localizedDescription)\n")
                }
            default: break
            }
        }
        append("Connecting...\n")
        c.start(queue: .main)
    }

    func trust(host: String, port: String) {
        UserDefaults.standard.set(newFingerprint, forKey: "pin:\(host):\(port)")
        newFingerprint = nil
    }

    func forget(host: String, port: String) {
        UserDefaults.standard.removeObject(forKey: "pin:\(host):\(port)")
        append("Fingerprint removed.\n")
    }

    func disconnect() {
        pinger?.invalidate()
        conn?.cancel()
        conn = nil
        connected = false
        control = false
        screen = nil
    }

    func command(_ line: String) {
        let s = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return }
        append("> \(s)\n")
        let parts = s.split(whereSeparator: \.isWhitespace).map(String.init)
        let name = parts[0].lowercased()
        let arg = parts.dropFirst().joined(separator: " ")

        if s == "clear" { log = "" }
        else if !connected && ["ff", "forget", "forget fingerprint"].contains(s.lowercased()) {
            let saved = UserDefaults.standard
            forget(host: saved.string(forKey: "host") ?? "", port: saved.string(forKey: "port") ?? "47800")
        }
        else if !connected { append("Connect first\n") }
        else if s == "take control" || (["sc", "tk"].contains(name) && arg.isEmpty) { setControl(!control) }
        else if ["sc", "tk"].contains(name) && ["low", "mid", "high"].contains(arg.lowercased()) {
            quality = arg.lowercased()
            UserDefaults.standard.set(quality, forKey: "quality")
            append("Screen quality: \(quality)\n")
            if control { send(.cmd, "sc \(quality)") } else { setControl(true) }
        }
        else if ["yt", "sp", "spotify", "vol", "sound"].contains(name) && !arg.isEmpty { send(.cmd, "\(name) \(arg)") }
        else { send(.cmd, s) }
    }

    func setControl(_ on: Bool) {
        control = on
        screen = nil
        if on { send(.cmd, "sc \(quality)") }
        send(.cmd, on ? "sc on" : "sc off")
    }

    func send(_ type: Msg, _ text: String) {
        let body = Data(text.utf8)
        var packet = Data([type.rawValue])
        withUnsafeBytes(of: UInt32(body.count).bigEndian) { packet.append(contentsOf: $0) }
        packet.append(body)
        conn?.send(content: packet, completion: .contentProcessed { _ in })
    }

    private func read(_ c: NWConnection, _ count: Int, _ done: @escaping (Data) -> Void) {
        if count == 0 { return done(Data()) }
        c.receive(minimumIncompleteLength: count, maximumLength: count) { [weak self] data, _, _, error in
            guard let self, self.conn === c else { return }
            guard let data, data.count == count, error == nil else {
                self.append(self.connected ? "Connection closed\n" : "Rejected: wrong password or temporary lockout\n")
                let wasConnected = self.connected
                if !wasConnected { self.login = nil }
                if self.control { self.resumeControl = true }
                self.disconnect()
                if wasConnected && self.leftAt == nil { self.reconnect() }
                return
            }
            done(data)
        }
    }

    private func receive(_ c: NWConnection) {
        read(c, 5) { [weak self] head in
            let b = [UInt8](head)
            let n = b[1...4].reduce(0) { $0 << 8 | Int($1) }
            guard n <= 120 * 1024 * 1024 else { self?.disconnect(); return }
            self?.read(c, n) { body in
                self?.handle(Msg(rawValue: b[0]), body)
                self?.receive(c)
            }
        }
    }

    private func handle(_ type: Msg?, _ body: Data) {
        switch type {
        case .authOk:
            connected = true
            login = pending
            if resumeControl {
                resumeControl = false
                setControl(true)
            }
            append("Connected. Type help\n")
            pinger = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { [weak self] _ in
                self?.send(.cmd, "")
            }
        case .text: append(String(decoding: body, as: UTF8.self))
        case .frame: if control { screen = UIImage(data: body) }
        case .file: save(body)
        default: break
        }
    }

    private func save(_ body: Data) {
        guard let zero = body.firstIndex(of: 0) else { return }
        let raw = String(decoding: body[..<zero], as: UTF8.self)
        let name = (raw as NSString).lastPathComponent
        let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(name)
        do {
            try Data(body[body.index(after: zero)...]).write(to: url)
            files.removeAll { $0 == url }
            files.append(url)
            append("Saved to iPhone: \(name)\n")
        } catch {
            append("Save failed: \(error.localizedDescription)\n")
        }
    }

    private func append(_ s: String) {
        log += s.replacingOccurrences(of: "\r", with: "")
        if log.count > 20000 { log = String(log.suffix(15000)) }
    }
}
