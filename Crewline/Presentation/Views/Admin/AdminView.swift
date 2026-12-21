import SwiftUI

public struct AdminView: View {
    @Environment(DIContainer.self) private var container
    let currentUser: User
    let onOpenSettings: () -> Void

    @State private var viewModel: AdminViewModel?
    @State private var showBuilder = false

    public init(currentUser: User, onOpenSettings: @escaping () -> Void) {
        self.currentUser = currentUser
        self.onOpenSettings = onOpenSettings
    }

    public var body: some View {
        Group {
            if let vm = viewModel {
                List {
                    Section("Inspection Templates (\(vm.templates.count))") {
                        if vm.templates.isEmpty {
                            CrewEmptyState(
                                icon: "list.bullet.clipboard",
                                title: "No templates yet",
                                message: "Build your first template to get started.",
                                actionTitle: "Create Template"
                            ) {
                                showBuilder = true
                            }
                        } else {
                            ForEach(vm.templates) { tpl in
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack {
                                        Text(tpl.name)
                                            .crewTypography(.headline)
                                        Spacer()
                                        CrewBadge("v\(tpl.version)", style: .primary)
                                    }
                                    Text("\(tpl.sections.count) sections • \(tpl.sections.flatMap(\.items).count) items")
                                        .crewTypography(.caption1)
                                        .foregroundStyle(CrewColor.textSecondary)
                                }
                            }
                        }
                        Button("Build New Template Version", systemImage: "plus.circle.fill") {
                            showBuilder = true
                        }
                    }

                    Section("Sites (\(vm.sites.count))") {
                        ForEach(vm.sites) { site in
                            VStack(alignment: .leading) {
                                Text(site.name).crewTypography(.subhead).fontWeight(.semibold)
                                Text(site.address).crewTypography(.caption1).foregroundStyle(CrewColor.textSecondary)
                            }
                        }
                    }

                    Section("Assets (\(vm.assets.count))") {
                        ForEach(vm.assets) { asset in
                            VStack(alignment: .leading) {
                                Text(asset.name).crewTypography(.subhead).fontWeight(.semibold)
                                Text("\(asset.category) • \(asset.serial)").crewTypography(.caption1).foregroundStyle(CrewColor.textSecondary)
                            }
                        }
                    }

                    Section("Team & Roles (\(vm.users.count))") {
                        ForEach(vm.users) { user in
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(user.name).crewTypography(.subhead)
                                    Text(user.email).crewTypography(.caption1).foregroundStyle(CrewColor.textSecondary)
                                }
                                Spacer()
                                CrewBadge(user.role.displayName, style: .neutral)
                            }
                        }
                    }
                }
            } else {
                ProgressView("Loading admin configuration…")
            }
        }
        .navigationTitle("Admin")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(action: onOpenSettings) { Image(systemName: "person.crop.circle") }
            }
        }
        .task {
            if viewModel == nil {
                let vm = AdminViewModel(container: container, user: currentUser)
                viewModel = vm
                await vm.load()
            } else {
                await viewModel?.load()
            }
        }
        .sheet(isPresented: $showBuilder) {
            if let vm = viewModel {
                TemplateBuilderView(baseTemplate: vm.templates.first) { draft in
                    _ = await vm.publishTemplate(draft)
                }
            }
        }
    }
}

public struct TemplateBuilderView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var sizeClass

    @State private var templateName: String
    @State private var templateGroupID: String
    @State private var sections: [InspectionSection]
    @State private var selectedSectionID: String?
    @State private var newItemPrompt = ""
    @State private var newItemType: InspectionItemType = .boolean
    @State private var newItemRequired = false
    @State private var enableSmartLogic = false
    @State private var whenItemID = ""
    @State private var equalsValue = "true"

    let onPublish: (InspectionTemplate) async -> Void

    public init(baseTemplate: InspectionTemplate?, onPublish: @escaping (InspectionTemplate) async -> Void) {
        self._templateName = State(initialValue: baseTemplate?.name ?? "Custom Field Inspection")
        self._templateGroupID = State(initialValue: baseTemplate?.templateGroupID ?? "grp_\(ULIDGenerator.generate())")
        let initialSections = baseTemplate?.sections ?? [
            InspectionSection(id: "sec_\(ULIDGenerator.generate())", title: "General Checks", items: [])
        ]
        self._sections = State(initialValue: initialSections)
        self._selectedSectionID = State(initialValue: initialSections.first?.id)
        self.onPublish = onPublish
    }

    public var body: some View {
        NavigationStack {
            Group {
                if sizeClass == .regular {
                    HStack(spacing: 0) {
                        sectionsPane
                            .frame(width: 280)
                        Divider()
                        itemEditorPane
                    }
                } else {
                    List {
                        Section("Template Name") {
                            TextField("Name", text: $templateName)
                        }
                        ForEach(sections) { section in
                            Section(section.title) {
                                ForEach(section.items) { item in
                                    itemRow(item)
                                }
                            }
                        }
                        addSectionAndItemControls
                    }
                }
            }
            .navigationTitle("Template Builder")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Publish") {
                        let draft = InspectionTemplate(
                            id: "tpl_draft",
                            templateGroupID: templateGroupID,
                            version: 1,
                            name: templateName,
                            sections: sections
                        )
                        Task {
                            await onPublish(draft)
                            dismiss()
                        }
                    }
                    .disabled(templateName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || sections.isEmpty)
                }
            }
        }
    }

    private var sectionsPane: some View {
        List(selection: $selectedSectionID) {
            Section("Template") {
                TextField("Template Name", text: $templateName)
            }
            Section("Sections") {
                ForEach(sections) { sec in
                    Text("\(sec.title) (\(sec.items.count))")
                        .tag(sec.id)
                }
                Button("Add Section", systemImage: "plus") {
                    let sec = InspectionSection(id: "sec_\(ULIDGenerator.generate())", title: "Section \(sections.count + 1)", items: [])
                    sections.append(sec)
                    selectedSectionID = sec.id
                }
            }
        }
    }

    private var itemEditorPane: some View {
        List {
            if let idx = sections.firstIndex(where: { $0.id == selectedSectionID }) {
                Section("Items in \(sections[idx].title)") {
                    ForEach(sections[idx].items) { item in
                        itemRow(item)
                    }
                }
            }
            addSectionAndItemControls
        }
    }

    private var addSectionAndItemControls: some View {
        Section("Add Inspection Item") {
            TextField("Item prompt…", text: $newItemPrompt)
            Picker("Type", selection: $newItemType) {
                ForEach(InspectionItemType.allCases, id: \.self) { t in
                    Text(t.displayName).tag(t)
                }
            }
            Toggle("Required", isOn: $newItemRequired)
            Toggle("Add Smart Logic (Show When)", isOn: $enableSmartLogic)
            if enableSmartLogic {
                let allItems = sections.flatMap(\.items)
                if !allItems.isEmpty {
                    Picker("Trigger Item", selection: $whenItemID) {
                        Text("Select item").tag("")
                        ForEach(allItems) { it in
                            Text(it.prompt).tag(it.id)
                        }
                    }
                    TextField("Equals value (e.g., true)", text: $equalsValue)
                }
            }
            Button("Add Item to Section") {
                addItem()
            }
            .disabled(newItemPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }

    private func itemRow(_ item: InspectionItem) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(item.prompt).crewTypography(.subhead)
                if item.required {
                    Text("*").foregroundStyle(CrewColor.accent)
                }
                Spacer()
                CrewBadge(item.type.displayName, style: .neutral)
            }
            if !item.logic.isEmpty {
                CrewBadge("Smart Logic (\(item.logic.count))", style: .primary)
            }
        }
    }

    private func addItem() {
        let targetIdx = sections.firstIndex(where: { $0.id == selectedSectionID }) ?? 0
        guard sections.indices.contains(targetIdx) else { return }
        var logic: [SmartLogicRule] = []
        if enableSmartLogic, !whenItemID.isEmpty {
            logic.append(SmartLogicRule(whenItemID: whenItemID, op: .equals, value: equalsValue, thenAction: .show))
        }
        let choices: [String] = (newItemType == .singleChoice || newItemType == .multiChoice)
            ? ["Pass", "Needs Attention", "Fail"]
            : []
        let item = InspectionItem(
            id: "itm_\(ULIDGenerator.generate())",
            prompt: newItemPrompt.trimmingCharacters(in: .whitespacesAndNewlines),
            type: newItemType,
            required: newItemRequired,
            choices: choices,
            logic: logic
        )
        sections[targetIdx].items.append(item)
        newItemPrompt = ""
        newItemRequired = false
        enableSmartLogic = false
    }
}
