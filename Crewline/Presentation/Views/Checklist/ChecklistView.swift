import SwiftUI

public struct ChecklistView: View {
    @Environment(DIContainer.self) private var container
    let currentUser: User
    let workOrderID: String
    let template: InspectionTemplate
    let existingResponses: [InspectionResponse]
    let onOpenPhotoCapture: () -> Void
    let onOpenSignaturePad: () -> Void
    let onSaved: () -> Void

    @State private var viewModel: ChecklistViewModel?

    public init(
        currentUser: User,
        workOrderID: String,
        template: InspectionTemplate,
        existingResponses: [InspectionResponse],
        onOpenPhotoCapture: @escaping () -> Void,
        onOpenSignaturePad: @escaping () -> Void,
        onSaved: @escaping () -> Void
    ) {
        self.currentUser = currentUser
        self.workOrderID = workOrderID
        self.template = template
        self.existingResponses = existingResponses
        self.onOpenPhotoCapture = onOpenPhotoCapture
        self.onOpenSignaturePad = onOpenSignaturePad
        self.onSaved = onSaved
    }

    public var body: some View {
        Group {
            if let vm = viewModel {
                checklistBody(vm)
            } else {
                ProgressView("Loading checklist…")
            }
        }
        .onAppear {
            if viewModel == nil {
                viewModel = ChecklistViewModel(
                    container: container,
                    user: currentUser,
                    workOrderID: workOrderID,
                    template: template,
                    existingResponses: existingResponses
                )
            }
        }
    }

    @ViewBuilder
    private func checklistBody(_ vm: ChecklistViewModel) -> some View {
        VStack(alignment: .leading, spacing: CrewLayout.insetM) {
            CrewCard {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(template.name)
                            .crewTypography(.headline)
                            .foregroundStyle(CrewColor.textPrimary)
                        Text("Pinned Template v\(template.version)")
                            .crewTypography(.caption1)
                            .foregroundStyle(CrewColor.textSecondary)
                    }
                    Spacer()
                    ZStack {
                        Circle()
                            .stroke(CrewColor.divider, lineWidth: 5)
                        Circle()
                            .trim(from: 0, to: vm.progress)
                            .stroke(CrewColor.primary, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                        Text("\(Int(vm.progress * 100))%")
                            .crewTypography(.caption2)
                            .fontWeight(.semibold)
                    }
                    .frame(width: 48, height: 48)
                    .accessibilityLabel("Checklist completion \(Int(vm.progress * 100)) percent")
                }
            }

            if let err = vm.validationError {
                CrewErrorBanner(title: "Checklist Validation", message: err)
            }

            if vm.isSaved {
                CrewErrorBanner(
                    title: "Checklist Saved",
                    message: "Responses stored locally and queued for sync.",
                    icon: "checkmark.circle.fill",
                    isWarningOnly: true
                )
            }

            ForEach(template.sections) { section in
                let visibleItems = section.items.filter { vm.evaluation[$0.id]?.isVisible ?? true }
                if !visibleItems.isEmpty {
                    CrewCard {
                        VStack(alignment: .leading, spacing: CrewLayout.insetM) {
                            Text(section.title)
                                .crewTypography(.title2)
                                .foregroundStyle(CrewColor.textPrimary)

                            ForEach(visibleItems) { item in
                                let isReq = vm.evaluation[item.id]?.isRequired ?? item.required
                                itemControl(vm, item: item, isRequired: isReq)
                                if item.id != visibleItems.last?.id {
                                    Divider()
                                }
                            }
                        }
                    }
                }
            }

            Button("Validate & Save Checklist") {
                Task {
                    if await vm.saveResponses(validateRequired: true) {
                        onSaved()
                    }
                }
            }
            .buttonStyle(CrewButtonStyle(.success))
        }
    }

    @ViewBuilder
    private func itemControl(_ vm: ChecklistViewModel, item: InspectionItem, isRequired: Bool) -> some View {
        let answer = vm.answers[item.id] ?? ""
        VStack(alignment: .leading, spacing: CrewLayout.insetS) {
            HStack(alignment: .firstTextBaseline) {
                Text(item.prompt)
                    .crewTypography(.body)
                    .foregroundStyle(CrewColor.textPrimary)
                if isRequired {
                    Text("*")
                        .foregroundStyle(CrewColor.accent)
                        .accessibilityLabel("Required")
                }
            }

            switch item.type {
            case .boolean:
                HStack(spacing: CrewLayout.insetS) {
                    CrewChip("Yes", isSelected: answer == "true") {
                        vm.setAnswer("true", for: item.id)
                    }
                    CrewChip("No", isSelected: answer == "false") {
                        vm.setAnswer("false", for: item.id)
                    }
                }
            case .singleChoice:
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: CrewLayout.insetS) {
                        ForEach(item.choices, id: \.self) { choice in
                            CrewChip(choice, isSelected: answer == choice) {
                                vm.setAnswer(choice, for: item.id)
                            }
                        }
                    }
                }
            case .multiChoice:
                let selectedSet = Set(answer.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) })
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: CrewLayout.insetS) {
                        ForEach(item.choices, id: \.self) { choice in
                            CrewChip(choice, isSelected: selectedSet.contains(choice)) {
                                var next = selectedSet
                                if next.contains(choice) { next.remove(choice) } else { next.insert(choice) }
                                vm.setAnswer(next.sorted().joined(separator: ", "), for: item.id)
                            }
                        }
                    }
                }
            case .numeric:
                let numericVal = Double(answer) ?? (item.min ?? 0)
                HStack {
                    TextField("Enter value", text: Binding(
                        get: { vm.answers[item.id] ?? "" },
                        set: { vm.setAnswer($0, for: item.id) }
                    ))
                    .keyboardType(.decimalPad)
                    .textFieldStyle(.roundedBorder)
                    Stepper("", value: Binding(
                        get: { numericVal },
                        set: { vm.setAnswer(String(format: "%.1f", $0), for: item.id) }
                    ), in: (item.min ?? -1000)...(item.max ?? 10000), step: 1.0)
                    .labelsHidden()
                }
            case .text:
                CrewTextField(
                    title: "",
                    placeholder: "Enter observation or finding…",
                    text: Binding(
                        get: { vm.answers[item.id] ?? "" },
                        set: { vm.setAnswer($0, for: item.id) }
                    ),
                    isMultiline: true
                )
            case .photo:
                HStack {
                    Button(answer.isEmpty ? "Capture Inspection Photo" : "Photo Linked ✓") {
                        vm.setAnswer("photo_captured", for: item.id)
                        onOpenPhotoCapture()
                    }
                    .buttonStyle(CrewButtonStyle(.outline))
                }
            case .signature:
                HStack {
                    Button(answer.isEmpty ? "Capture Sign-off Signature" : "Signature Captured ✓") {
                        vm.setAnswer("signature_captured", for: item.id)
                        onOpenSignaturePad()
                    }
                    .buttonStyle(CrewButtonStyle(.outline))
                }
            }
        }
    }
}
