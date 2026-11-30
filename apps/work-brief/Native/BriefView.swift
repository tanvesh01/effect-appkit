import EffectSwiftUI
import SwiftUI

private struct Evidence: Decodable { let source, text, url: String }
private struct Brief: Decodable, Identifiable {
    let id, title, summary, updatedAt, layout: String
    let evidence: [Evidence]
    var date: Date? {
        (try? Date(updatedAt, strategy: .iso8601.time(includingFractionalSeconds: true))) ?? (try? Date(updatedAt, strategy: .iso8601))
    }
}
private struct Connection: Decodable { let name, url, tokenEnv: String; let tools: [String] }
private struct BriefProps: Decodable {
    let briefs: [Brief], connectors: [Connection]
    let discovery: Connection?
    let section, selected, pending, error: String
    var brief: Brief? { briefs.first { $0.id == selected } }
}
private struct BriefEvent: Encodable { let action, value: String }

@MainActor func briefRegistration(backend: URL) -> NativeViewRegistration {
    NativeViewRegistration(name: "WorkBriefShell") { (props: BriefProps, emit: @escaping @MainActor (BriefEvent) -> Void) in
        BriefShell(props: props, backend: backend) { action, value in
            emit(BriefEvent(action: action, value: value))
        }
    }
}

private func webURL(_ value: String) -> URL? {
    guard let parts = URLComponents(string: value), parts.scheme?.lowercased() == "https",
          let host = parts.host, !host.isEmpty, parts.user == nil, parts.password == nil else { return nil }
    return parts.url
}

private struct Frost: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) var opaque
    func body(content: Content) -> some View {
        if opaque { content.background(.background, in: Capsule()) }
        else {
            #if compiler(>=6.2)
            if #available(macOS 26, *) { content.glassEffect(.regular, in: .capsule) }
            else { content.background(.regularMaterial, in: Capsule()) }
            #else
            content.background(.regularMaterial, in: Capsule())
            #endif
        }
    }
}

private struct BriefShell: View {
    let props: BriefProps
    let backend: URL
    let send: @MainActor (String, String) -> Void
    @Environment(\.accessibilityReduceTransparency) var opaque
    @Environment(\.colorScheme) var scheme
    @State private var question = ""
    @State private var started = false
    @State private var sending = false
    private var busy: Bool { sending || !props.pending.isEmpty }
    private let defaultQuestion = "What should I focus on today? Connect the most important decisions, commitments and blockers across my authorized sources. Cite the evidence for each connection."
    @State private var lastQuestion = ""
    @State private var lastRequestID = ""

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 5) {
                Text("Workspace").font(.caption.weight(.semibold)).foregroundStyle(.secondary).padding(.leading, 10).padding(.bottom, 4)
                nav("Today", "Today’s brief", "sun.max")
                nav("Past", "Past briefs", "clock")
                Spacer()
                nav("Settings", "Settings", "gearshape")
            }.padding(.horizontal, 10).padding(.top, 62).padding(.bottom, 16).frame(width: 155)
            Divider()
            VStack(alignment: .leading, spacing: 13) {
                HStack {
                    Text("Work brief").font(.headline).foregroundStyle(.secondary)
                    Spacer()
                    HStack(spacing: 6) {
                        if busy { ProgressView().controlSize(.small) }
                        else { Circle().fill(props.error.isEmpty && props.brief != nil ? Color.green : .secondary).frame(width: 6, height: 6) }
                        Text(status).font(.caption)
                    }.padding(.horizontal, 12).padding(.vertical, 7).modifier(Frost())
                }
                if !props.error.isEmpty {
                    HStack(alignment: .top) {
                        Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange)
                        Text(props.error).textSelection(.enabled)
                        Spacer()
                        Button("Reload") { run(.init(op: "state")) }.disabled(busy)
                    }.padding(10).background(.background, in: RoundedRectangle(cornerRadius: 8))
                }
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        if props.section == "Settings" {
                            ConnectionSettings(connections: props.connectors, discovery: props.discovery, busy: busy, run: run)
                        } else if let brief = props.brief {
                            if props.section == "Past" { Button("All past briefs") { send("section", "Past") } }
                            else if !props.connectors.isEmpty {
                                Button("Prepare a fresh brief") { ask(defaultQuestion) }.disabled(busy)
                            }
                            reader(brief)
                        } else if props.section == "Past" { history }
                        else { welcome }
                    }.padding(28).frame(maxWidth: .infinity, alignment: .leading)
                }.frame(maxWidth: .infinity, maxHeight: .infinity).background(.background, in: RoundedRectangle(cornerRadius: 13))
                    .overlay { RoundedRectangle(cornerRadius: 13).strokeBorder(.primary.opacity(0.09)).allowsHitTesting(false) }
                if props.section != "Settings" && (props.section != "Past" || props.brief != nil) { composer }
            }.padding(.horizontal, 16).padding(.top, 18).padding(.bottom, 15)
        }.background {
            ZStack {
                Rectangle().fill(.background)
                if !opaque {
                    LinearGradient(colors: [Color.indigo.opacity(scheme == .dark ? 0.19 : 0.10), .cyan.opacity(0.06), .orange.opacity(0.16)], startPoint: .topLeading, endPoint: .bottomTrailing)
                }
            }
        }.ignoresSafeArea()
        .task { if !started { started = true; run(.init(op: "state")) } }
        .onChange(of: props.pending) { previous, current in
            if previous == "ask", current.isEmpty, props.error.isEmpty {
                question = ""; lastQuestion = ""; lastRequestID = ""
            }
        }
    }

    private var status: String {
        switch props.pending {
        case "ask": return "Preparing brief…"
        case "state": return "Loading workspace…"
        case "discover": return "Finding read tools…"
        case "connect": return "Connecting…"
        case "disconnect": return "Disconnecting…"
        default:
            if !props.error.isEmpty { return "Needs attention" }
            if let date = props.brief?.date { return "Updated " + date.formatted(date: .omitted, time: .shortened) }
            return props.connectors.isEmpty ? "No sources" : "\(props.connectors.count) configured"
        }
    }

    private func nav(_ section: String, _ title: String, _ icon: String) -> some View {
        Button { send("section", section) } label: {
            Label(title, systemImage: icon).padding(.horizontal, 9).frame(maxWidth: .infinity, alignment: .leading).frame(height: 33)
                .background(props.section == section ? Color.primary.opacity(0.08) : .clear, in: RoundedRectangle(cornerRadius: 7)).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(props.section == section ? .isSelected : [])
    }

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 15) {
            Text(Date.now.formatted(.dateTime.weekday(.wide).month(.wide).day())).font(.subheadline).foregroundStyle(.secondary)
            Text("Today’s brief").font(.largeTitle.bold())
            if busy { Text("Waiting for the local backend…").foregroundStyle(.secondary) }
            else if props.connectors.isEmpty {
                Text("Connect a work source to get started.").font(.title2)
                Text("Choose the read tools Pi may use. Ask for a brief to bring decisions, meetings, and open work together with their sources.")
                Button("Configure sources") { send("section", "Settings") }
            } else {
                Text("What needs your attention today?").font(.title2)
                Text("Create a brief from your configured sources, or ask a specific question below.")
                Button("Prepare today’s brief") { ask(defaultQuestion) }.buttonStyle(.borderedProminent)
            }
        }
    }

    private func reader(_ brief: Brief) -> some View {
        VStack(alignment: .leading, spacing: 17) {
            if let date = brief.date { Text(date.formatted(.dateTime.weekday(.wide).month(.wide).day())).font(.subheadline).foregroundStyle(.secondary) }
            Text(brief.title).font(.system(size: 33, weight: .semibold)).textSelection(.enabled)
            Text(brief.summary).font(.system(size: 20)).lineSpacing(5).textSelection(.enabled)
            Divider().padding(.vertical, 5)
            Text(brief.layout == "timeline" ? "What Pi found · Timeline" : "What Pi found").font(.headline)
            if brief.evidence.isEmpty { Text("No supporting sources returned.").foregroundStyle(.secondary) }
            ForEach(brief.evidence.indices, id: \.self) { i in
                let item = brief.evidence[i]
                HStack(alignment: .top, spacing: 12) {
                    if brief.layout == "timeline" { Text("\(i + 1)").font(.caption.monospacedDigit()).foregroundStyle(.secondary) }
                    Text(item.source).font(.subheadline.weight(.medium)).foregroundStyle(.secondary).frame(width: 92, alignment: .leading)
                    Text(item.text).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                    if let url = webURL(item.url) {
                        Link(destination: url) { Image(systemName: "arrow.up.right.square") }.accessibilityLabel("Open source: \(item.source)")
                    }
                }
            }
        }
    }

    private var history: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Past briefs").font(.largeTitle.bold())
            if props.briefs.isEmpty { Text("Your saved briefs will appear here.").foregroundStyle(.secondary) }
            ForEach(props.briefs) { brief in
                Button { send("select", brief.id) } label: {
                    HStack { VStack(alignment: .leading, spacing: 4) {
                        Text(brief.title).font(.headline)
                        if let date = brief.date { Text(date.formatted()).font(.caption).foregroundStyle(.secondary) }
                    }; Spacer(); Image(systemName: "chevron.right").foregroundStyle(.secondary) }.contentShape(Rectangle())
                }.buttonStyle(.plain)
                Divider()
            }
        }
    }

    private var composer: some View {
        HStack {
            TextField(props.brief == nil ? "Ask across your sources…" : "Ask a follow-up about this brief…", text: $question).textFieldStyle(.plain).onSubmit(submit)
            Button(action: submit) { Image(systemName: "arrow.up.circle.fill").font(.title2) }.buttonStyle(.plain).accessibilityLabel("Send question")
        }.padding(.leading, 17).padding(.trailing, 10).padding(.vertical, 10).modifier(Frost()).disabled(busy || props.connectors.isEmpty)
    }
    private func submit() {
        let text = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !busy, !props.connectors.isEmpty, !text.isEmpty else { return }
        guard text.utf16.count <= 8000 else { send("failure", "Enter a question of up to 8,000 characters."); return }
        let context = props.brief.map { "Regarding the saved brief ‘\($0.title)’ (\($0.updatedAt)):\n\($0.summary)\n\n" } ?? ""
        let prefix = String(decoding: context.utf16.prefix(8000 - text.utf16.count), as: UTF16.self)
        ask(prefix + text)
    }
    private func ask(_ text: String) {
        if lastQuestion != text || lastRequestID.isEmpty {
            lastQuestion = text; lastRequestID = UUID().uuidString
        }
        run(.init(op: "ask", question: text, requestId: lastRequestID))
    }
    private func run(_ command: BriefCommand) {
        guard !sending else { return }
        sending = true
        send("begin", command.op)
        Task { @MainActor in
            defer { sending = false }
            do { send("snapshot", try await requestBrief(command, backend: backend)) }
            catch { send("failure", error.localizedDescription) }
        }
    }
}

private struct ConnectionSettings: View {
    let connections: [Connection], discovery: Connection?, busy: Bool
    let run: (BriefCommand) -> Void
    @State private var preset = "Linear"
    @State private var name = "Linear"
    @State private var endpoint = "https://mcp.linear.app/mcp/readonly"
    @State private var chosen: Set<String> = []
    @State private var variable = ""
    private var catalog: [String]? {
        guard let discovery, discovery.name == name, discovery.url == endpoint, discovery.tokenEnv == variable else { return nil }
        return discovery.tools
    }
    private var valid: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && webURL(endpoint) != nil &&
            (variable.isEmpty || variable.range(of: #"^[A-Z_][A-Z0-9_]{0,127}$"#, options: .regularExpression) != nil)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Settings").font(.largeTitle.bold())
            Text("Work sources").font(.title2.weight(.semibold))
            Text("Only approve tools that read information. Each source must be an HTTPS MCP server you trust. Use accounts scoped to the work you want included.").foregroundStyle(.secondary)
            if connections.isEmpty { Text("No sources configured.").font(.subheadline) }
            ForEach(connections, id: \.name) { connection in
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(connection.name).font(.headline)
                        Text(connection.url).textSelection(.enabled)
                        Text(connection.tools.joined(separator: ", ")).font(.caption).foregroundStyle(.secondary)
                    }; Spacer(); Button("Disconnect") { run(.init(op: "disconnect", name: connection.name)) }
                }
            }
            Divider()
            Text("Configure a source").font(.headline)
            Picker("Service", selection: $preset) {
                ForEach(["Linear", "Granola", "Discord MCP", "Custom MCP"], id: \.self) { Text($0) }
            }.onChange(of: preset) { _, provider in
                name = provider == "Custom MCP" ? "" : provider
                endpoint = provider == "Linear" ? "https://mcp.linear.app/mcp/readonly" : provider == "Granola" ? "https://mcp.granola.ai/mcp" : ""
                chosen = []; variable = ""
            }
            LabeledContent("Name") { TextField("Source name", text: $name) }
            LabeledContent("Endpoint") { TextField("https://…", text: $endpoint) }
            LabeledContent("Token variable") { TextField("Optional environment variable name", text: $variable) }
            Text("Linear and Granola can authorize in your browser. For a custom server, enter the uppercase name of a launch environment variable with a read-only token, never the token itself. Discord requires a trusted MCP endpoint, not a webhook.").font(.caption).foregroundStyle(.secondary)
            Button("Find read tools") {
                chosen = []
                run(.init(op: "discover", name: name, url: endpoint, tools: [], tokenEnv: variable))
            }.disabled(!valid)
            if let catalog {
                if catalog.isEmpty { Text("This server exposed no eligible read tools.").foregroundStyle(.secondary) }
                else {
                    Text("Allow Pi to use").font(.headline)
                    ForEach(catalog, id: \.self) { tool in
                        Toggle(tool, isOn: Binding(get: { chosen.contains(tool) }, set: { enabled in
                            if enabled { chosen.insert(tool) } else { chosen.remove(tool) }
                        }))
                    }
                    Button("Connect selected tools") {
                        run(.init(op: "connect", name: name, url: endpoint, tools: catalog.filter(chosen.contains), tokenEnv: variable))
                    }.disabled(chosen.isDisjoint(with: catalog)).buttonStyle(.borderedProminent)
                }
            }
        }.disabled(busy)
    }
}
