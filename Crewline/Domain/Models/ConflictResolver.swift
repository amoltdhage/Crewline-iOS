import Foundation

public struct ConflictResolutionOutput: Equatable, Sendable {
    public let mergedWorkOrder: WorkOrder
    public let auditEvents: [TimelineEvent]
    public let reassignmentNotice: String?

    public init(mergedWorkOrder: WorkOrder, auditEvents: [TimelineEvent], reassignmentNotice: String?) {
        self.mergedWorkOrder = mergedWorkOrder
        self.auditEvents = auditEvents
        self.reassignmentNotice = reassignmentNotice
    }
}

/// Deterministic conflict resolution rules per PRD §11:
/// - Server is authority on cross-entity states (pendingApproval, approved, rejected).
/// - Last-writer-wins on tech-controlled states, appending an audit TimelineEvent if superseded.
/// - Field edits merge by `updatedAt` per field group without whole-record clobbering.
/// - Assignment changes preserve local evidence and surface a reassignment notice.
/// - Template version is pinned at job start and never upgraded mid-job.
public enum ConflictResolver {

    public static func resolve(
        local: WorkOrder,
        remote: WorkOrder,
        actorID: String,
        now: Date = Date()
    ) -> ConflictResolutionOutput {
        var merged = local
        var events: [TimelineEvent] = []
        var notice: String?

        // 1. State conflict resolution
        if local.state != remote.state {
            if !remote.state.isTechControlled {
                // Server owns cross-entity approval states
                let previous = local.state
                merged.state = remote.state
                merged.rejectionNote = remote.rejectionNote ?? local.rejectionNote
                events.append(TimelineEvent(
                    id: ULIDGenerator.generate(date: now),
                    workOrderID: local.id,
                    type: .conflict,
                    actorID: actorID,
                    at: now,
                    payloadJSON: "{\"rule\":\"server_approval_authority\",\"superseded\":\"\(previous.rawValue)\",\"adopted\":\"\(remote.state.rawValue)\"}"
                ))
            } else {
                // Tech-controlled state: LWW by updatedAt, record audit event
                let remoteTime = remote.serverUpdatedAt ?? remote.updatedAt
                if remoteTime > local.updatedAt {
                    let previous = local.state
                    merged.state = remote.state
                    events.append(TimelineEvent(
                        id: ULIDGenerator.generate(date: now),
                        workOrderID: local.id,
                        type: .conflict,
                        actorID: actorID,
                        at: now,
                        payloadJSON: "{\"rule\":\"lww_state\",\"superseded\":\"\(previous.rawValue)\",\"adopted\":\"\(remote.state.rawValue)\"}"
                    ))
                } else {
                    events.append(TimelineEvent(
                        id: ULIDGenerator.generate(date: now),
                        workOrderID: local.id,
                        type: .conflict,
                        actorID: actorID,
                        at: now,
                        payloadJSON: "{\"rule\":\"lww_state\",\"superseded\":\"\(remote.state.rawValue)\",\"keptLocal\":\"\(local.state.rawValue)\"}"
                    ))
                }
            }
        }

        // 2. Assignment conflict: never discard local evidence, emit reassigned notice
        if local.assignedTo != remote.assignedTo, let newAssignee = remote.assignedTo {
            merged.assignedTo = newAssignee
            notice = "Job reassigned — local evidence preserved. Contact dispatcher before final submit."
            events.append(TimelineEvent(
                id: ULIDGenerator.generate(date: now),
                workOrderID: local.id,
                type: .reassigned,
                actorID: actorID,
                at: now,
                payloadJSON: "{\"from\":\"\(local.assignedTo ?? "unassigned")\",\"to\":\"\(newAssignee)\"}"
            ))
        }

        // 3. Field-level merge by updatedAt (descriptive metadata vs execution state)
        let remoteTime = remote.serverUpdatedAt ?? remote.updatedAt
        if remoteTime > local.updatedAt {
            merged.title = remote.title
            merged.description = remote.description
            merged.priority = remote.priority
            merged.scheduledFor = remote.scheduledFor
            merged.dueAt = remote.dueAt
        }

        // 4. Template version pinned at job start (never upgraded mid-job)
        if merged.templateVersionID == nil {
            merged.templateVersionID = remote.templateVersionID
        }

        merged.version = max(local.version, remote.version)
        merged.serverUpdatedAt = remote.serverUpdatedAt ?? remoteTime
        merged.updatedAt = max(local.updatedAt, remoteTime)

        return ConflictResolutionOutput(
            mergedWorkOrder: merged,
            auditEvents: events,
            reassignmentNotice: notice
        )
    }
}
