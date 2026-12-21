import Foundation

public struct ItemEvaluationState: Equatable, Sendable {
    public var isVisible: Bool
    public var isRequired: Bool

    public init(isVisible: Bool, isRequired: Bool) {
        self.isVisible = isVisible
        self.isRequired = isRequired
    }
}

/// Pure Swift offline smart-logic evaluator for dynamic inspection checklists (PRD FR-5, Roadmap Phase 3).
public struct SmartLogicEngine: Sendable {

    public static func evaluate(
        template: InspectionTemplate,
        answeredItems: [String: String]
    ) -> [String: ItemEvaluationState] {
        var result: [String: ItemEvaluationState] = [:]

        for section in template.sections {
            for item in section.items {
                var isVisible = true
                var isRequired = item.required

                for rule in item.logic {
                    let triggered = evaluateRule(rule, against: answeredItems[rule.whenItemID])
                    switch rule.thenAction {
                    case .show:
                        // If a "show" rule is attached, item stays hidden unless the condition is met
                        if !triggered {
                            isVisible = false
                        }
                    case .hide:
                        if triggered {
                            isVisible = false
                        }
                    case .require:
                        if triggered {
                            isRequired = true
                        }
                    }
                }

                // Hidden items cannot block submission as required
                if !isVisible {
                    isRequired = false
                }
                result[item.id] = ItemEvaluationState(isVisible: isVisible, isRequired: isRequired)
            }
        }
        return result
    }

    public static func evaluateRule(_ rule: SmartLogicRule, against answer: String?) -> Bool {
        let actual = (answer ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let target = rule.value.trimmingCharacters(in: .whitespacesAndNewlines)

        switch rule.op {
        case .equals:
            return actual.caseInsensitiveCompare(target) == .orderedSame
        case .notEquals:
            return !actual.isEmpty && actual.caseInsensitiveCompare(target) != .orderedSame
        case .gt:
            guard let a = Double(actual), let t = Double(target) else { return false }
            return a > t
        case .lt:
            guard let a = Double(actual), let t = Double(target) else { return false }
            return a < t
        case .includes:
            let selected = actual
                .split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            return selected.contains(target.lowercased())
        }
    }

    /// Returns IDs of visible, required items that are currently unanswered.
    public static func missingRequiredItems(
        template: InspectionTemplate,
        answeredItems: [String: String]
    ) -> [InspectionItem] {
        let states = evaluate(template: template, answeredItems: answeredItems)
        var missing: [InspectionItem] = []
        for section in template.sections {
            for item in section.items {
                guard let state = states[item.id], state.isVisible, state.isRequired else { continue }
                let value = (answeredItems[item.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                if value.isEmpty {
                    missing.append(item)
                }
            }
        }
        return missing
    }
}
