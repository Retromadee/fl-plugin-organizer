import Foundation
import OrganizerCore
import SwiftUI

struct ContentView: View {
    @StateObject private var model = ViewModel()
    @State private var search = ""
    @State private var selection: Placement.ID?

    private var rows: [Placement] {
        guard !search.isEmpty else { return model.placements }
        return model.placements.filter {
            $0.entry.name.localizedCaseInsensitiveContains(search)
                || $0.manufacturer.localizedCaseInsensitiveContains(search)
                || $0.categories.contains { $0.localizedCaseInsensitiveContains(search) }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            table
            Divider()
            footer
        }
        .searchable(text: $search, prompt: "Filter plugins")
        .onAppear { model.scan() }
        .sheet(item: $model.editing) { placement in
            EditSheet(placement: placement) { maker, cats in
                model.save(placement, manufacturer: maker, categories: cats)
            }
        }
        .alert("Heads up", isPresented: Binding(
            get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } }
        )) {
            Button("OK") { model.errorMessage = nil }
        } message: {
            Text(model.errorMessage ?? "")
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: "folder")
                    .foregroundStyle(.secondary)
                Text(model.databaseURL.map { ($0.path as NSString).abbreviatingWithTildeInPath } ?? "FL Studio's plugin database wasn't found")
                    .lineLimit(1).truncationMode(.middle)
                    .foregroundStyle(model.databaseURL == nil ? .red : .primary)
                Spacer()
                Button("Choose…") { model.chooseDatabase() }
            }
            HStack(spacing: 20) {
                Picker("Organize", selection: $model.source) {
                    ForEach(SourceMode.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                Toggle("Move loose presets into “Default”", isOn: $model.moveOriginals)
                    .disabled(model.source != .favorites)
                    .help("Keeps the top of FL Studio's Effects list clean: only the new folders and Default remain.")
                Toggle("Replace existing copies", isOn: $model.overwrite)
                Spacer()
            }
            .fixedSize(horizontal: false, vertical: true)
            .font(.callout)
        }
        .padding(14)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var table: some View {
        Table(rows, selection: $selection) {
            TableColumn("Plugin") { p in Text(p.entry.name) }
                .width(min: 160, ideal: 240)
            TableColumn("Manufacturer") { p in
                Text(p.manufacturer).foregroundStyle(p.manufacturer == "Unknown" ? .orange : .primary)
            }
            .width(min: 120, ideal: 170)
            TableColumn("Category") { p in
                Text(p.categories.joined(separator: ", "))
                    .foregroundStyle(p.categoryBasis == .fallback ? .orange : .primary)
            }
            .width(min: 120, ideal: 170)
            TableColumn("Based on") { p in
                Text(p.categoryBasis.title).foregroundStyle(.secondary)
            }
            .width(min: 90, ideal: 110)
        }
        .contextMenu(forSelectionType: Placement.ID.self) { ids in
            Button("Edit…") { edit(ids.first) }
        } primaryAction: { ids in
            edit(ids.first)
        }
        .overlay {
            if model.busy && model.placements.isEmpty { ProgressView() }
        }
    }

    private var footer: some View {
        HStack {
            if model.busy { ProgressView().controlSize(.small) }
            Text(model.status).foregroundStyle(.secondary)
            if model.needsReview > 0 && !model.busy {
                Text("· \(model.needsReview) to check (orange). Double-click a row to fix it.")
                    .foregroundStyle(.orange)
            }
            Spacer()
            Button("Undo last run") { model.undo() }
                .disabled(!model.canUndo || model.busy)
            Button("Show in Finder") { model.reveal() }
                .disabled(model.databaseURL == nil)
            Button("Organize") { model.organize() }
                .keyboardShortcut(.defaultAction)
                .disabled(model.placements.isEmpty || model.busy)
        }
        .font(.callout)
        .padding(12)
    }

    private func edit(_ id: Placement.ID?) {
        guard let id, let p = model.placements.first(where: { $0.id == id }) else { return }
        model.editing = p
    }
}

struct EditSheet: View {
    let placement: Placement
    let onSave: (String, [String]) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var manufacturer = ""
    @State private var selected: Set<String> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(placement.entry.name).font(.title3.bold())
            if let path = placement.entry.pluginPath {
                Text(path).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            TextField("Manufacturer", text: $manufacturer)
            Text("Categories").font(.headline)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), alignment: .leading)], alignment: .leading) {
                ForEach(Categories.all, id: \.self) { cat in
                    Toggle(cat, isOn: Binding(
                        get: { selected.contains(cat) },
                        set: { on in if on { selected.insert(cat) } else { selected.remove(cat) } }
                    ))
                }
            }
            Text("Your edits are remembered for next time.").font(.caption).foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    let cats = Categories.all.filter(selected.contains)
                    onSave(manufacturer.trimmingCharacters(in: .whitespaces), cats)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(selected.isEmpty || manufacturer.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 460)
        .onAppear {
            manufacturer = placement.manufacturer
            selected = Set(placement.categories)
        }
    }
}
