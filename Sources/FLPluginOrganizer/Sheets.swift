import Foundation
import OrganizerCore
import SwiftUI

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

struct ProjectFoldersSheet: View {
    @ObservedObject var model: ViewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Project folders").font(.title3.bold())
            Text("Usage is worked out by reading your FL Studio projects (.flp). Add every folder where you keep projects. Autosaves count toward their song. Nothing is changed.")
                .font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            List {
                ForEach(model.projectFolders, id: \.self) { url in
                    HStack {
                        Image(systemName: "folder")
                        Text((url.path as NSString).abbreviatingWithTildeInPath).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Button(role: .destructive) {
                            model.projectFolders.removeAll { $0 == url }
                        } label: { Image(systemName: "minus.circle") }
                        .buttonStyle(.borderless)
                    }
                }
            }
            .frame(minHeight: 140)
            HStack {
                Button("Add Folder…") { model.addProjectFolder() }
                Spacer()
                Button("Done") { model.scanUsage(); dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 520)
    }
}

struct RemoveSheet: View {
    let plan: ViewModel.RemovalPlan
    let onConfirm: () -> Void
    @Environment(\.dismiss) private var dismiss

    private var title: String {
        plan.mode == .presets ? "Remove from FL Studio's lists" : "Uninstall plugins"
    }
    private var explanation: String {
        plan.mode == .presets
            ? "These preset files will be moved to the Trash, so the plugins disappear from your Effects folders. The plugins stay installed and can still be found in FL Studio's plugin database."
            : "These plugin files will be moved to the Trash. The plugins will no longer load in FL Studio or other apps that use VST/AU/CLAP. Pro Tools (AAX) plugins aren't touched. Projects that use them will show them as missing."
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(title, systemImage: plan.mode == .presets ? "minus.circle" : "trash")
                .font(.title3.bold())
            Text(explanation).font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if !plan.files.isEmpty {
                Text("\(plan.files.count) files from \(plan.plugins.count) plugins:").font(.headline)
                List(plan.files, id: \.self) { url in
                    Text((url.path as NSString).abbreviatingWithTildeInPath)
                        .font(.caption.monospaced()).lineLimit(1).truncationMode(.middle)
                }
                .frame(minHeight: 120, maxHeight: 220)
            }
            if !plan.blocked.isEmpty {
                Text("Skipped:").font(.headline)
                ForEach(plan.blocked, id: \.name) { item in
                    Text("\(item.name): \(item.reason)").font(.caption).foregroundStyle(.orange)
                }
            }
            Text("Everything goes to the Trash. To undo, open the Trash and choose Put Back.")
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Move to Trash", role: .destructive) { onConfirm(); dismiss() }
                    .disabled(plan.files.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 560)
    }
}
