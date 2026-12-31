import SwiftUI
import CoreExtendedNFC
import SwiftUIX

struct NFCTagView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var appManager: AppManager
    @State private var showingAddRecord = false
    @State private var tag: NFCTag
    @State private var showingExport = false
    let isModal: Bool
    private var nfcService = NFCService.shared

    init(tag: NFCTag = NFCTag(), isModal: Bool = false) {
        _tag = State(initialValue: tag)
        self.isModal = isModal
    }

    var body: some View {
        List {
            Section {
                HStack(spacing: 12) {
                    Image(systemName: tag.cardCategory.icon)
                        .font(.title3.weight(.medium))
                        .foregroundStyle(tag.cardCategory.color)
                        .frame(width: 42, height: 42)
                        .background(tag.cardCategory.color.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                    VStack(alignment: .leading, spacing: 3) {
                        TextField("Card name", text: $tag.name).font(.headline)
                        Text([tag.applicationType, tag.family, tag.specification].filter { $0 != "Unknown" }.joined(separator: " · "))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 3)
            } header: {
                if appManager.isCardPreview { Text("Preview · Sample information") }
            }
            switch tag.cardCategory {
            case .ndef:
                ndefSection
            case .transit:
                summarySection(title: "Transit information", issuerLabel: "Operator", referenceLabel: "Card reference")
            case .payment:
                summarySection(title: "Payment card", issuerLabel: "Issuer", referenceLabel: "Masked number")
            case .passport:
                summarySection(title: "Passport", issuerLabel: "Document", referenceLabel: "Masked reference")
            case .unknown:
                Section("Capabilities") {
                    Text("Card information only. No standard NDEF application detected.")
                        .foregroundStyle(.secondary)
                }
            }
            Section("Card information") {
                LabeledContent("Type", value: tag.applicationType)
                if !tag.tagFamily.isEmpty { LabeledContent("Chip family", value: tag.family) }
                if !tag.isoStandard.isEmpty { LabeledContent("Protocol", value: tag.specification) }
                if !tag.uid.isEmpty && (tag.cardCategory == .ndef || tag.cardCategory == .unknown) {
                    LabeledContent("UID", value: tag.serialNumber)
                }
                if tag.memorySize > 0 { LabeledContent("NDEF capacity", value: "\(tag.memorySize) B") }
                if let writable = tag.isWritable { LabeledContent("Writable", value: writable ? "Yes" : "No") }
                if tag.canEditNDEF { LabeledContent("Used", value: "\(tag.usedSize) B") }
            }
            Section {
                Button { showingExport = true } label: { Label("Export to File", systemImage: "square.and.arrow.up") }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(tag.name.isEmpty ? "Card" : tag.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if isModal {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") { saveTag(); dismiss() }.disabled(tag.name.isEmpty)
            }
        }
        .sheet(isPresented: $showingAddRecord) {
            NFCRecordEditorView { tag.records.append($0) }
                .presentationDetents([.medium, .large])
        }
        .shareFile(isPresented: $showingExport, document: (try? JSONEncoder().encode(tag)) ?? Data(), filename: "\(appManager.appName)-\(tag.name).json")
        .onAppear {
            if tag.name.isEmpty { tag.name = tag.uid.isEmpty ? "New NDEF draft" : "\(tag.family) card" }
        }
    }

    private var ndefSection: some View {
        Section {
            ForEach(tag.records) { record in
                NavigationLink {
                    RecordDetailView(record: record) { updated in
                        if let index = tag.records.firstIndex(where: { $0.id == updated.id }) { tag.records[index] = updated }
                    }
                } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(record.displayType).font(.headline)
                        Text(record.displayContent.isEmpty ? "<empty>" : record.displayContent)
                            .font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                    }
                }
            }
            .onDelete { tag.records.remove(atOffsets: $0) }
            Button { writeToTag() } label: { Label("Write to Tag", systemImage: "wave.3.right") }
                .disabled(tag.records.isEmpty)
        } header: {
            HStack {
                Text("Records (\(tag.records.count))")
                Spacer()
                Button { showingAddRecord = true } label: {
                    Image(systemName: "plus")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.tint)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Add record")
            }
        }
    }

    private func summarySection(title: String, issuerLabel: String, referenceLabel: String) -> some View {
        Section(title) {
            if let issuer = tag.summary?.issuer { LabeledContent(issuerLabel, value: issuer) }
            if let reference = tag.summary?.maskedReference { LabeledContent(referenceLabel, value: reference) }
            if let description = tag.summary?.description { LabeledContent("Status", value: description) }
            if tag.summary == nil { Text("No additional information saved.").foregroundStyle(.secondary) }
        }
    }

    private func saveTag() {
        tag.timestamp = Date()
        appManager.saveTag(tag)
    }

    private func writeToTag() {
        guard !appManager.isCardPreview else { return }
        Task {
            do { try await nfcService.write(records: tag.records) }
            catch {
                if let alert = NFCFailure.presentation(for: error, writing: true) {
                    appManager.showAlert(title: alert.title, message: alert.message)
                }
            }
        }
    }
}
