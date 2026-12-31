//
//  RecordDetailView.swift
//  EasyNFC
//
//  Created by Lsong on 2/28/25.
//
import SwiftUI
import SwiftUIX

// 记录详情视图
struct RecordDetailView: View {
    @State private var record: NFCRecord
    @State private var showingEditor = false
    var onSave: ((NFCRecord) -> Void)?

    init(record: NFCRecord, onSave: ((NFCRecord) -> Void)? = nil) {
        _record = State(initialValue: record)
        self.onSave = onSave
    }
    
    var body: some View {
        List {
            Section(header: Text("Basic")) {
                LabeledText(label: "Format", value: record.displayFormat)
                LabeledText(label: "Type", value: record.displayType)
                LabeledText(label: "Payload Size", value: "\(record.payload.count) bytes")
            }
            
            Section(header: Text("Content")) {
                VStack(alignment: .leading, spacing: 4) {
                    if record.isURI {
                        if let url = URL(string: record.displayContent) {
                            Link(destination: url) {
                                HStack {
                                    VStack(alignment: .leading) {
                                        Text(record.displayContent)
                                    }
                                    Spacer()
                                    Image(systemName: "arrow.up.right.square")
                                        .foregroundColor(.blue)
                                }
                            }
                            .padding()
                        }
                    } else {
                        Text(record.displayContent)
                            .font(.body)
                            .padding()
                    }
                }
                .contextMenu {
                    Button {
                        UIPasteboard.general.string = record.displayContent
                    } label: {
                        Label("Copy to clipboard", systemImage: "document.on.clipboard")
                    }
                }
            }
            
            Section("Raw") {
                VStack(alignment: .leading, spacing: 4) {
//                    Text(String(data: record.payload, encoding: .utf8)!)
//                        .font(.body)
//                        .padding()
//                    
//                    Divider()
                    
                    Text(NFCTag.dataToHexString(record.payload))
                        .font(.body)
                        .foregroundColor(.secondary)
                        .padding()
                }
                .contextMenu {
                    Button {
                        UIPasteboard.general.string = NFCTag.dataToHexString(record.payload)
                    } label: {
                        Label("Copy to clipboard", systemImage: "document.on.clipboard")
                    }
                }
            }
        }
        .listStyle(InsetGroupedListStyle())
        .navigationTitle("Record Details")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if onSave != nil && record.canEdit {
                ToolbarItem(placement: .navigationBarTrailing) { Button("Edit") { showingEditor = true } }
            }
        }
        .sheet(isPresented: $showingEditor) {
            NFCRecordEditorView(record: record) { updated in
                record = updated
                onSave?(updated)
            }
        }
    }
}
