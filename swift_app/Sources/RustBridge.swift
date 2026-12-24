import Foundation

struct PayloadAction: Codable, Identifiable, Equatable {
    let id: String
    let label: String
}

struct PayloadClassification: Codable, Equatable {
    let kind: String
    let is_secret: Bool
    let masked_preview: String
    let summary: String
    let actions: [PayloadAction]
}

struct RankedClipResult: Codable {
    let id: String
    let score: Double
}

struct FileDropInfo: Codable {
    let port: Int?
    let token: String?
    let files: [String]?
    let error: String?
}

struct AgentStatusItem: Codable, Identifiable, Equatable {
    var id: String { "\(agent)-\(ts_ms)" }
    let agent: String
    let state: String
    let detail: String
    let ts_ms: UInt64
}

struct AgentApprovalItem: Codable, Identifiable, Equatable {
    let id: String
    let agent: String
    let action: String
    let payload: String
    let digest: String
}

struct AgentEventsPayload: Codable {
    let statuses: [AgentStatusItem]
    let pending_approvals: [AgentApprovalItem]
}

enum RustCore {
    private static func consume(_ ptr: UnsafeMutablePointer<CChar>?) -> String {
        guard let ptr else { return "" }
        defer { dweep_free_string(ptr) }
        return String(cString: ptr)
    }

    static func sha256(_ text: String) -> String {
        text.withCString { consume(dweep_sha256_hex($0)) }
    }

    static func classify(_ text: String) -> PayloadClassification {
        let json = text.withCString { consume(dweep_classify_payload($0)) }
        if let data = json.data(using: .utf8),
           let decoded = try? JSONDecoder().decode(PayloadClassification.self, from: data) {
            return decoded
        }
        return PayloadClassification(
            kind: "text",
            is_secret: false,
            masked_preview: String(text.prefix(100)),
            summary: "Text",
            actions: []
        )
    }

    static func runAction(_ action: String, text: String) -> String {
        action.withCString { actPtr in
            text.withCString { txtPtr in
                consume(dweep_run_action(actPtr, txtPtr))
            }
        }
    }

    static func rankClips(query: String, queryVec: [Float], clipsJSON: String) -> [RankedClipResult] {
        let raw: String = query.withCString { qPtr in
            clipsJSON.withCString { clipsPtr in
                if queryVec.isEmpty {
                    return consume(dweep_rank_clips(qPtr, nil, 0, clipsPtr))
                }
                return queryVec.withUnsafeBufferPointer { buf in
                    consume(dweep_rank_clips(qPtr, buf.baseAddress, UInt32(buf.count), clipsPtr))
                }
            }
        }
        guard let data = raw.data(using: .utf8),
              let res = try? JSONDecoder().decode([RankedClipResult].self, from: data) else {
            return []
        }
        return res
    }

    static func startFileDrop(paths: [String]) -> FileDropInfo? {
        guard let jsonData = try? JSONEncoder().encode(paths),
              let jsonStr = String(data: jsonData, encoding: .utf8) else { return nil }
        let out = jsonStr.withCString { consume(dweep_start_file_drop($0)) }
        guard let data = out.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(FileDropInfo.self, from: data)
    }

    static func stopFileDrop() {
        dweep_stop_file_drop()
    }

    static func startAgentSocket(at path: String) -> String {
        path.withCString { consume(dweep_start_agent_socket($0)) }
    }

    static func pollAgentEvents() -> AgentEventsPayload {
        let raw = consume(dweep_poll_agent_events())
        if let data = raw.data(using: .utf8),
           let decoded = try? JSONDecoder().decode(AgentEventsPayload.self, from: data) {
            return decoded
        }
        return AgentEventsPayload(statuses: [], pending_approvals: [])
    }

    static func resolveApproval(id: String, approved: Bool) -> String {
        id.withCString { consume(dweep_resolve_approval($0, approved ? 1 : 0)) }
    }

    static func enqueueTestApproval(agent: String, action: String, payload: String) -> String {
        agent.withCString { aPtr in
            action.withCString { actPtr in
                payload.withCString { pPtr in
                    consume(dweep_enqueue_test_approval(aPtr, actPtr, pPtr))
                }
            }
        }
    }
}
