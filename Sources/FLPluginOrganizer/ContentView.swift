import Foundation
import OrganizerCore
import SwiftUI

/// Sortable text for the table columns.
extension Placement {
    var name: String { entry.name }
    var categoryText: String { categories.joined(separator: ", ") }
    var basisText: String { categoryBasis.title }
}

private let allPluginsID = "\u{0}all"

struct ContentView: View {
    @StateObject private var model = ViewModel()
    @State private var search = ""
    @State private var selection: Placement.ID?
    @State private var folder: String? = allPluginsID
    @State private var sortOrder = [KeyPathComparator(\Placement.name, comparator: .localizedStandard)]
    @State private var showFolderNames = false

    private var rows: [Placement] {
        var list = model.placements
        if let folder, folder != allPluginsID {
            list = list.filter { p in p.currentFolders.contains { $0 == folder || $0.hasPrefix(folder + "/") } }
        }
        if !search.isEmpty {
            list = list.filter {
                $0.name.localizedCaseInsensitiveContains(search)
                    || $0.manufacturer.localizedCaseInsensitiveContains(search)
                    || $0.categoryText.localizedCaseInsensitiveContains(search)
            }
        }
        return list.sorted(using: sortOrder)
    }

    var body: some View {
        NavigationSplitView {
            sidebar
                .navigationSplitViewColumnWidth(min: 200, ideal: 240)
        } detail: {
            VStack(spacing: 0) {
                header
                Divider()
                table
                Divider()
                footer
            }
        }
        .searchable(text: $search, placement: .toolbar, prompt: "Filter plugins")
        .onAppear { model.scan() }
        .sheet(item: $model.editing) { placement in
            EditSheet(placement: placement, categories: model.allCategories) { maker, cats in
                model.save(placement, manufacturer: maker, categories: cats)
            }
        }
        .sheet(isPresented: $showFolderNames) {
            FolderNamesSheet(category: $model.categoryFolderName, manufacturer: $model.manufacturerFolderName) {
                model.scan()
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

    // MARK: Sidebar: what's in the Effects folder right now

    private var sidebar: some View {
        List(selection: $folder) {
            Label("All plugins", systemImage: "square.grid.2x2")
                .badge(model.placements.count)
                .tag(allPluginsID)
            Section("Your Effects folder") {
                if model.tree.isEmpty {
                    Text("No folders yet").foregroundStyle(.secondary)
                }
                OutlineGroup(model.tree, children: \.children) { node in
                    Label(node.name, systemImage: "folder")
                        .badge(node.presetCount)
                        .tag(node.path)
                }
            }
        }
        .listStyle(.sidebar)
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: "folder").foregroundStyle(.secondary)
                Text(model.databaseURL.map { ($0.path as NSString).abbreviatingWithTildeInPath }
                     ?? "FL Studio's plugin database wasn't found")
                    .lineLimit(1).truncationMode(.middle)
                    .foregroundStyle(model.databaseURL == nil ? .red : .primary)
                Spacer()
                Button("Choose…") { model.chooseDatabase() }
            }
            HStack(spacing: 16) {
                Picker("Show", selection: $model.source) {
                    ForEach(SourceMode.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                Button {
                    showFolderNames = true
                } label: {
                    Label("Folders: \(model.categoryFolderName) · \(model.manufacturerFolderName)", systemImage: "folder.badge.gearshape")
                }
                .help("Rename the two folders plugins are sorted into")
                Spacer()
            }
            .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 16) {
                Toggle("Move loose presets into “Default”", isOn: $model.moveOriginals)
                    .disabled(model.source != .favorites)
                    .help("Keeps the top of FL Studio's Effects list clean: only your folders and Default remain.")
                Toggle("Replace existing copies", isOn: $model.overwrite)
                Spacer()
            }
            .fixedSize(horizontal: false, vertical: true)
            .font(.callout)
        }
        .padding(14)
        .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: Table

    private var table: some View {
        Table(rows, selection: $selection, sortOrder: $sortOrder) {
            TableColumn("Plugin", value: \.name, comparator: .localizedStandard) { p in Text(p.name) }
                .width(min: 160, ideal: 240)
            TableColumn("Manufacturer", value: \.manufacturer, comparator: .localizedStandard) { p in
                Text(p.manufacturer).foregroundStyle(p.manufacturer == "Unknown" ? .orange : .primary)
            }
            .width(min: 120, ideal: 170)
            TableColumn("Category", value: \.categoryText, comparator: .localizedStandard) { p in
                Text(p.categoryText).foregroundStyle(p.categoryBasis == .fallback ? .orange : .primary)
            }
            .width(min: 120, ideal: 170)
            TableColumn("Status", value: \.basisText) { p in
                if model.targets(p).allSatisfy(p.currentFolders.contains) {
                    Label("In place", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                } else {
                    Text("To add · \(p.basisText)").foregroundStyle(.secondary)
                }
            }
            .width(min: 110, ideal: 150)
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

    // MARK: Footer

    private var footer: some View {
        let todo = model.missing.count
        return HStack {
            if model.busy { ProgressView().controlSize(.small) }
            Text(model.status).foregroundStyle(.secondary)
            if model.needsReview > 0 && !model.busy {
                Text("· \(model.needsReview) to check (orange)").foregroundStyle(.orange)
            }
            Spacer()
            Button("Undo last run") { model.undo() }
                .disabled(!model.canUndo || model.busy)
            Button("Show in Finder") { model.reveal() }
                .disabled(model.databaseURL == nil)
            Button(todo == 0 ? "All organized" : "Organize \(todo)") { model.organize() }
                .buttonStyle(.borderedProminent)
                .disabled(todo == 0 || model.busy)
                .help("Copies only the missing presets. Nothing already in your folders is changed.")
        }
        .font(.callout)
        .padding(12)
    }

    private func edit(_ id: Placement.ID?) {
        guard let id, let p = model.placements.first(where: { $0.id == id }) else { return }
        model.editing = p
    }
}

// MARK: - Sheets

struct FolderNamesSheet: View {
    @Binding var category: String
    @Binding var manufacturer: String
    let onDone: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Folder names").font(.title3.bold())
            Text("Plugins are sorted into these two folders inside FL Studio's Effects folder. If you already have folders with other names, type those names so they're recognised.")
                .font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Form {
                TextField("Categories folder", text: $category, prompt: Text(OrganizerOptions.defaultCategoryFolderName))
                TextField("Manufacturers folder", text: $manufacturer, prompt: Text(OrganizerOptions.defaultManufacturerFolderName))
            }
            HStack {
                Button("Use defaults") {
                    category = OrganizerOptions.defaultCategoryFolderName
                    manufacturer = OrganizerOptions.defaultManufacturerFolderName
                }
                Spacer()
                Button("Done") { onDone(); dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 440)
    }
}

struct EditSheet: View {
    let placement: Placement
    let categories: [String]
    let onSave: (String, [String]) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var manufacturer = ""
    @State private var selected: Set<String> = []
    @State private var extra: [String] = []
    @State private var newCategory = ""

    private var options: [String] { categories + extra.filter { !categories.contains($0) } }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(placement.name).font(.title3.bold())
            if let path = placement.entry.pluginPath {
                Text(path).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            TextField("Manufacturer", text: $manufacturer)
            Text("Categories").font(.headline)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), alignment: .leading)], alignment: .leading) {
                ForEach(options, id: \.self) { cat in
                    Toggle(cat, isOn: Binding(
                        get: { selected.contains(cat) },
                        set: { on in if on { selected.insert(cat) } else { selected.remove(cat) } }
                    ))
                }
            }
            HStack {
                TextField("New category name", text: $newCategory)
                    .onSubmit(addCategory)
                Button("Add", action: addCategory)
                    .disabled(newCategory.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            Text("Your edits are remembered for next time.").font(.caption).foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    onSave(manufacturer.trimmingCharacters(in: .whitespaces), options.filter(selected.contains))
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(selected.isEmpty || manufacturer.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 480)
        .onAppear {
            manufacturer = placement.manufacturer
            selected = Set(placement.categories)
            extra = placement.categories
        }
    }

    private func addCategory() {
        let name = newCategory.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        if !options.contains(name) { extra.append(name) }
        selected.insert(name)
        newCategory = ""
    }
}
