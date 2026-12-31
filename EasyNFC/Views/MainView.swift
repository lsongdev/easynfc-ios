import CoreExtendedNFC
import SwiftUI
import SwiftUIX

struct NFCMainView: View {
    private var nfcService = NFCService.shared
    @ObservedObject private var appManager = AppManager.shared
    @State private var showingWelcome = false
    @State private var showCreateSheet = false
    @State private var showingSettings = false
    @State private var searchText = ""
    @State private var scannedTag: NFCTag?
    @State private var path: [UUID] = []
    @State private var didAppear = false

    var filteredTags: [NFCTag] {
        guard !searchText.isEmpty else { return appManager.savedTags }
        return appManager.savedTags.filter { tag in
            [tag.name, tag.applicationType, tag.chipDescription, tag.specification, tag.listReference ?? "", tag.summary?.issuer ?? "", tag.amiibo?.character ?? "", tag.amiibo?.amiiboSeries ?? ""]
                .contains { $0.localizedCaseInsensitiveContains(searchText) }
        }
    }

    var body: some View {
        NavigationStack(path: $path) {
            List {
                Section {
                    ForEach(filteredTags) { tag in
                        NavigationLink(value: tag.id) { CardRow(tag: tag) }
                    }
                    .onDelete(perform: deleteItems)
                } header: {
                    if appManager.isCardPreview { Text("Preview · Sample cards") }
                }
                if filteredTags.isEmpty {
                    EmptyStateView(
                        title: searchText.isEmpty ? "No Saved Cards" : "No Matching Cards",
                        systemImage: "tag.slash",
                        description: searchText.isEmpty ? "Scan a card or create an NDEF draft." : "Try another search."
                    )
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Cards")
            .searchable(text: $searchText, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search cards")
            .toolbar {
                ToolbarItemGroup(placement: .navigationBarTrailing) {
                    Button(action: handleReadNFC) { Image(systemName: "wave.3.right") }
                        .accessibilityLabel("Scan card")
                        .disabled(appManager.isCardPreview)
                    Button { showCreateSheet = true } label: { Image(systemName: "plus") }
                        .accessibilityLabel("Create NDEF draft")
                    Button { showingSettings = true } label: { Image(systemName: "gearshape") }
                        .accessibilityLabel("Settings")
                }
            }
            .navigationDestination(for: UUID.self) { id in
                if let tag = appManager.savedTags.first(where: { $0.id == id }) {
                    NFCTagView(tag: tag)
                }
            }
            .sheet(isPresented: $showingSettings) {
                SettingsView().presentationDetents([.medium, .large]).presentationDragIndicator(.hidden)
            }
            .sheet(isPresented: $showingWelcome) { WelcomeView().interactiveDismissDisabled() }
            .sheet(isPresented: $showCreateSheet) { NavigationStack { NFCTagView(isModal: true) } }
            .sheet(item: $scannedTag) { tag in NavigationStack { NFCTagView(tag: tag, isModal: true) } }
            .onAppear {
                guard !didAppear else { return }
                didAppear = true
                showingWelcome = appManager.savedTags.isEmpty && !appManager.isCardPreview
                #if DEBUG
                if appManager.isCardPreview, let index = ProcessInfo.processInfo.arguments.firstIndex(of: "--preview-detail"),
                   ProcessInfo.processInfo.arguments.indices.contains(index + 1),
                   let category = CardCategory(rawValue: ProcessInfo.processInfo.arguments[index + 1]),
                   let tag = appManager.savedTags.first(where: { $0.cardCategory == category }) {
                    path = [tag.id]
                }
                #endif
            }
            .alert(appManager.alertTitle, isPresented: $appManager.showingAlert) { Button("OK", role: .cancel) {} } message: { Text(appManager.alertMessage) }
        }
        .tint(appManager.appTintColor.getColor())
        .fontDesign(appManager.appFontDesign.getFontDesign())
        .fontWidth(appManager.isCardPreview ? .standard : appManager.appFontWidth.getFontWidth())
        .environment(\.dynamicTypeSize, appManager.isCardPreview ? .large : appManager.appFontSize.getFontSize())
        .preferredColorScheme(appManager.colorSchemeMode.getColorScheme())
    }

    private func handleReadNFC() {
        Task {
            do { scannedTag = try await nfcService.read() }
            catch {
                if let alert = NFCFailure.presentation(for: error, writing: false) {
                    appManager.showAlert(title: alert.title, message: alert.message)
                }
            }
        }
    }

    private func deleteItems(at offsets: IndexSet) {
        let selected = offsets.map { filteredTags[$0] }
        selected.forEach(appManager.deleteTag)
    }
}

extension CardCategory {
    var icon: String {
        switch self {
        case .ndef: return "tag.fill"
        case .transit: return "tram.fill"
        case .payment: return "creditcard.fill"
        case .passport: return "book.closed.fill"
        case .amiibo: return "gamecontroller.fill"
        case .unknown: return "rectangle.portrait"
        }
    }
    var color: Color {
        switch self {
        case .ndef: return .green
        case .transit: return .blue
        case .payment: return .purple
        case .passport: return .brown
        case .amiibo: return .orange
        case .unknown: return .secondary
        }
    }
}

struct CardRow: View {
    let tag: NFCTag
    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            CardArtwork(tag: tag, size: tag.cardCategory == .amiibo ? 58 : 42)
            VStack(alignment: .leading, spacing: 3) {
                Text(tag.name.isEmpty ? tag.applicationType : tag.name).font(.headline)
                Text([tag.applicationType, tag.chipDescription, tag.specification].filter { $0 != "Unknown" }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
                    .lineLimit(2)
                Text([tag.listReference, tag.amiibo?.amiiboSeries ?? tag.summary?.issuer, tag.canEditNDEF ? "\(tag.records.count) records" : nil].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 6)
    }
}

struct CardArtwork: View {
    let tag: NFCTag
    let size: CGFloat
    var decorated = true

    var body: some View {
        AsyncImage(url: tag.amiibo?.imageURL) { phase in
            if case let .success(image) = phase {
                image.resizable().scaledToFit().padding(3)
            } else {
                Image(systemName: tag.cardCategory.icon)
                    .font(.title3.weight(.medium))
                    .foregroundStyle(tag.cardCategory.color)
            }
        }
        .frame(width: size, height: size)
        .background {
            if decorated && tag.amiibo?.imageURL == nil {
                RoundedRectangle(cornerRadius: 12)
                    .fill(tag.cardCategory.color.opacity(0.12))
            }
        }
        .accessibilityHidden(true)
    }
}
