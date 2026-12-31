import CoreExtendedNFC
import SwiftUI
import SwiftUIX

// MARK: - Main View
struct NFCMainView: View {
    private var nfcService = NFCService.shared
    
    @ObservedObject private var appManager = AppManager.shared
    @State private var showingWelcome = false
    @State private var showCreateSheet = false
    @State private var showingSettings = false
    @State private var searchText = ""
    @State private var scannedTag: NFCTag? = nil
    
    var filteredTags: [NFCTag] {
        if searchText.isEmpty {
            return appManager.savedTags
        }
        return appManager.savedTags.filter { tag in
            tag.serialNumber.lowercased().contains(searchText.lowercased()) ||
            tag.family.localizedCaseInsensitiveContains(searchText) ||
            tag.specification.localizedCaseInsensitiveContains(searchText) ||
            tag.name.localizedCaseInsensitiveContains(searchText)
        }
    }
    
    var body: some View {
        NavigationStack {
            
            List {
                ForEach(filteredTags) { tag in
                    NavigationLink(destination: NFCTagView(tag: tag)) {
                        tagRow(tag: tag)
                    }
                }
                .onDelete(perform: deleteItems)
                
                if appManager.savedTags.isEmpty {
                    EmptyStateView(
                        title: "No Saved Cards",
                        systemImage: "tag.slash",
                        description: "Press [+] to Scan or create a new tag to get started"
                    )
                }
            }
            .searchable(text: $searchText)
            .listStyle(.insetGrouped)
            .navigationTitle(appManager.appName)
            .navigationBarItems(trailing: HStack {
                addButton
                settingsButton
            })
            .sheet(isPresented: $showingSettings) {
                SettingsView()
                    .presentationDetents([.medium,.large])
                    .presentationDragIndicator(.hidden)
            }
            .sheet(isPresented: $showingWelcome) {
                WelcomeView()
                    .interactiveDismissDisabled()
            }
            .sheet(isPresented: $showCreateSheet) {
                NavigationView {
                    NFCTagView()
                }
            }
            .sheet(item: $scannedTag) { tag in
                NavigationView {
                    NFCTagView(tag: tag)
                }
            }
            .onAppear {
                showingWelcome = appManager.savedTags.isEmpty
            }
            .alert(appManager.alertTitle, isPresented: $appManager.showingAlert) {
                Button("OK", role: .cancel) { }
            } message: {
                Text(appManager.alertMessage)
            }
            .tint(appManager.appTintColor.getColor())
            .fontDesign(appManager.appFontDesign.getFontDesign())
            .fontWidth(appManager.appFontWidth.getFontWidth())
            .environment(\.dynamicTypeSize, appManager.appFontSize.getFontSize())
            .preferredColorScheme(appManager.colorSchemeMode.getColorScheme())
        }
    }
    
    private var addButton: some View {
        Menu {
            Button(action: handleReadNFC) {
                Label("Scan Card", systemImage: "wave.3.left")
            }
            
            Button(action: { showCreateSheet = true }) {
                Label("Create NDEF Draft", systemImage: "plus")
            }
        } label: {
            Image(systemName: "plus")
                .fontWeight(.semibold)
        }
    }
    
    private var settingsButton: some View {
        Button {
            showingSettings = true
        } label: {
            Image(systemName: "gear")
        }
    }
    
    // MARK: - Helper Methods
    
    private func handleReadNFC() {
        Task {
            do {
                let tag = try await nfcService.read()
                await MainActor.run {
                    scannedTag = tag
                }
            } catch where error.isNFCCancellation {
                return
            } catch {
                // Handle other errors
                await MainActor.run {
                    appManager.showAlert(
                        title: "Error",
                        message: "An unexpected error occurred: \(error.localizedDescription)"
                    )
                }
            }
        }
    }
    
    func tagRow(tag: NFCTag) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: tag.canEditNDEF ? "tag.fill" : "rectangle.portrait")
                .font(.title2).foregroundStyle(.tint)
                .frame(width: 32)
            VStack(alignment: .leading, spacing: 4) {
                Text(tag.name).font(.headline)
                Text("\(tag.applicationType) · \(tag.family)")
                    .font(.subheadline).foregroundStyle(.secondary)
                Text(tag.specification).font(.caption).foregroundStyle(.secondary)
                if !tag.serialNumber.isEmpty {
                    Text("UID: \(tag.serialNumber)").font(.caption.monospaced()).foregroundStyle(.secondary)
                }
                if tag.canEditNDEF { Text("\(tag.records.count) records").font(.caption) }
            }
            Spacer()
        }.padding(.vertical, 5)
    }

    private func deleteItems(at offsets: IndexSet) {
        let selected = offsets.map { filteredTags[$0] }
        selected.forEach(appManager.deleteTag)
    }
}
