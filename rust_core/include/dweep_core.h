#ifndef DWEEP_CORE_H
#define DWEEP_CORE_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/// Frees any C string returned by dweep_core functions.
void dweep_free_string(char *ptr);

/// Computes hex-encoded SHA-256 atomic intent digest for any UTF-8 input.
char *dweep_sha256_hex(const char *input);

/// Classifies clipboard/text payload, checks for secrets/PII, and returns JSON metadata + deterministic quick actions.
char *dweep_classify_payload(const char *text);

/// Executes a deterministic text transformation (e.g., "clean_url", "format_json", "dna_stats", "protein_stats", "extract_emails").
char *dweep_run_action(const char *action, const char *text);

/// Hybrid semantic + BM25 search across candidate clips passed as JSON array.
/// `query_vec` points to `vec_len` f32 floats (or NULL / 0 to skip vector scoring).
/// Each item in `clips_json` is {"id": "...", "text": "...", "pinned": bool, "ts": i64, "vec": [...]}.
char *dweep_rank_clips(
    const char *query,
    const float *query_vec,
    uint32_t vec_len,
    const char *clips_json
);

/// Starts or updates the LAN Wi-Fi File-Drop HTTP server for the JSON array of absolute file paths.
/// Returns JSON: {"port": u16, "token": "...", "files": [...]} or {"error": "..."}.
char *dweep_start_file_drop(const char *paths_json);

/// Stops active LAN Wi-Fi file sharing and revokes active tokens.
void dweep_stop_file_drop(void);

/// Starts the local Unix Domain Socket (`~/.dweep/agent.sock`) for optional local IPC events.
/// Returns socket path or error JSON.
char *dweep_start_agent_socket(const char *socket_path);

/// Polls pending agent statuses and cryptographic approval requests as JSON:
/// {"statuses": [...], "pending_approvals": [...]}.
char *dweep_poll_agent_events(void);

/// Submits a human decision (approve=1 / deny=0) for a pending approval request id.
/// Returns JSON confirmation with digest verification.
char *dweep_resolve_approval(const char *req_id, int32_t approved);

/// Pushes an internal test approval request (useful for verifying the notch firewall gate).
char *dweep_enqueue_test_approval(const char *agent, const char *action, const char *payload);

#ifdef __cplusplus
}
#endif

#endif /* DWEEP_CORE_H */
