import SwiftUI

@main
struct LocalPodApp: App {
    var body: some Scene { WindowGroup { ContentView().preferredColorScheme(.dark) } }
}

struct ContentView: View {
    @StateObject private var client = Client()
    @AppStorage("host") private var host = ""
    @AppStorage("port") private var port = "47800"
    @State private var password = ""
    @State private var line = ""
    @State private var rightClick = false
    @Environment(\.scenePhase) private var phase

    var body: some View {
        VStack(spacing: 8) {
            if !client.connected { loginPanel }
            if client.control { screenPanel }
            console
            ForEach(client.files.suffix(3), id: \.self) { url in
                ShareLink(item: url) { Label(url.lastPathComponent, systemImage: "square.and.arrow.up").lineLimit(1) }
            }
            HStack {
                Text(">").foregroundColor(.white)
                TextField("command", text: $line)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.send)
                    .onSubmit { client.command(line); line = "" }
            }
            .font(.system(.body, design: .monospaced))
        }
        .padding(8)
        .tint(.white)
        .onChange(of: phase) { value in
            if value == .background { client.background() }
            if value == .active { client.foreground() }
        }
        .alert("New PC", isPresented: Binding(get: { client.newFingerprint != nil },
                                               set: { if !$0 { client.newFingerprint = nil } })) {
            Button("It matches, trust") {
                client.trust(host: host, port: port)
                client.connect(host: host, port: port, password: password)
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Compare with the fingerprint shown on the PC:\n\(client.newFingerprint ?? "")")
        }
    }

    private var loginPanel: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                TextField("", text: $host, prompt: hint("PC IP address"))
                    .keyboardType(.numbersAndPunctuation)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .modifier(DarkField())
                TextField("", text: $port, prompt: hint("port"))
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.center)
                    .modifier(DarkField())
                    .frame(width: 96)
            }
            HStack(spacing: 8) {
                SecureField("", text: $password, prompt: hint("Password..."))
                    .submitLabel(.go)
                    .onSubmit { connect() }
                Button(action: connect) {
                    Text("connect")
                        .foregroundColor(.white)
                        .padding(.horizontal, 14)
                        .frame(height: 36)
                        .background(Color(white: 0.05), in: RoundedRectangle(cornerRadius: 9))
                }
                .buttonStyle(.plain)
            }
            .padding(.trailing, -10)
            .modifier(DarkField())
        }
        .padding(.top, 4)
    }

    private func hint(_ text: String) -> Text {
        Text(text).foregroundColor(Color(white: 0.4))
    }

    private func connect() {
        client.connect(host: host, port: port, password: password)
    }

    private var console: some View {
        ScrollViewReader { proxy in
            ScrollView {
                Text(client.log)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
                Color.clear.frame(height: 1).id("end")
            }
            .onChange(of: client.log) { _ in proxy.scrollTo("end") }
        }
    }

    private var screenPanel: some View {
        VStack {
            if let image = client.screen {
                ZoomScreen(image: image) { x, y in mouse(rightClick ? "r" : "l", x, y) }
                    .aspectRatio(image.size.width / image.size.height, contentMode: .fit)
                    .clipped()
            } else {
                ProgressView()
            }
            HStack(spacing: 20) {
                Button("Right click") { rightClick.toggle() }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color(white: rightClick ? 0.3 : 0), in: RoundedRectangle(cornerRadius: 8))
                Button("▲") { mouse("u", 0.5, 0.5) }
                Button("▼") { mouse("d", 0.5, 0.5) }
                Button("⏎") { client.send(.cmd, "key enter") }
                Button("⌫") { client.send(.cmd, "key back") }
                Button("Close") { client.setControl(false) }
            }
        }
    }

    private func mouse(_ kind: String, _ x: CGFloat, _ y: CGFloat) {
        client.send(.input, "\(kind) \(min(max(x, 0), 1)) \(min(max(y, 0), 1))")
    }
}

struct DarkField: ViewModifier {
    func body(content: Content) -> some View {
        content
            .foregroundColor(.white)
            .padding(.horizontal, 14)
            .frame(height: 46)
            .background(Color(white: 0.1), in: RoundedRectangle(cornerRadius: 12))
    }
}
