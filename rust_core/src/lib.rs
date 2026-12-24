pub mod classifier;
pub mod search;
pub mod server;
pub mod sha256;

use std::ffi::{CStr, CString};
use std::os::raw::c_char;
use std::slice;

fn to_c_str(s: String) -> *mut c_char {
    CString::new(s).unwrap_or_else(|_| CString::new("{}").unwrap()).into_raw()
}

unsafe fn from_c_str<'a>(ptr: *const c_char) -> &'a str {
    if ptr.is_null() {
        return "";
    }
    CStr::from_ptr(ptr).to_str().unwrap_or("")
}

#[no_mangle]
pub extern "C" fn dweep_free_string(ptr: *mut c_char) {
    if !ptr.is_null() {
        unsafe {
            let _ = CString::from_raw(ptr);
        }
    }
}

#[no_mangle]
pub extern "C" fn dweep_sha256_hex(input: *const c_char) -> *mut c_char {
    let s = unsafe { from_c_str(input) };
    to_c_str(sha256::sha256_hex(s.as_bytes()))
}

#[no_mangle]
pub extern "C" fn dweep_classify_payload(text: *const c_char) -> *mut c_char {
    let s = unsafe { from_c_str(text) };
    let c = classifier::classify_payload(s);
    to_c_str(classifier::classification_to_json(&c))
}

#[no_mangle]
pub extern "C" fn dweep_run_action(action: *const c_char, text: *const c_char) -> *mut c_char {
    let act = unsafe { from_c_str(action) };
    let txt = unsafe { from_c_str(text) };
    to_c_str(classifier::run_deterministic_action(act, txt))
}

#[no_mangle]
pub extern "C" fn dweep_rank_clips(
    query: *const c_char,
    query_vec: *const f32,
    vec_len: u32,
    clips_json: *const c_char,
) -> *mut c_char {
    let q = unsafe { from_c_str(query) };
    let clips_raw = unsafe { from_c_str(clips_json) };
    let qvec = if query_vec.is_null() || vec_len == 0 {
        &[]
    } else {
        unsafe { slice::from_raw_parts(query_vec, vec_len as usize) }
    };
    let clips = search::parse_clips_json(clips_raw);
    to_c_str(search::rank_clips(q, qvec, &clips))
}

#[no_mangle]
pub extern "C" fn dweep_start_file_drop(paths_json: *const c_char) -> *mut c_char {
    let s = unsafe { from_c_str(paths_json) };
    to_c_str(server::start_file_drop(s))
}

#[no_mangle]
pub extern "C" fn dweep_stop_file_drop() {
    server::stop_file_drop();
}

#[no_mangle]
pub extern "C" fn dweep_start_agent_socket(socket_path: *const c_char) -> *mut c_char {
    let s = unsafe { from_c_str(socket_path) };
    to_c_str(server::start_agent_socket(s))
}

#[no_mangle]
pub extern "C" fn dweep_poll_agent_events() -> *mut c_char {
    to_c_str(server::poll_agent_events())
}

#[no_mangle]
pub extern "C" fn dweep_resolve_approval(req_id: *const c_char, approved: i32) -> *mut c_char {
    let id = unsafe { from_c_str(req_id) };
    to_c_str(server::resolve_approval(id, approved != 0))
}

#[no_mangle]
pub extern "C" fn dweep_enqueue_test_approval(
    agent: *const c_char,
    action: *const c_char,
    payload: *const c_char,
) -> *mut c_char {
    let ag = unsafe { from_c_str(agent) };
    let ac = unsafe { from_c_str(action) };
    let pl = unsafe { from_c_str(payload) };
    to_c_str(server::enqueue_test_approval(ag, ac, pl))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn sha256_known_vector() {
        assert_eq!(
            sha256::sha256_hex(b"abc"),
            "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        );
    }

    #[test]
    fn secret_shield_masks_api_keys() {
        let c = classifier::classify_payload("sk-ant-api03-verysecretkeyvalue123456789");
        assert_eq!(c.kind, "secret");
        assert!(c.is_secret);
        assert!(c.masked_preview.contains("••••••"));
        assert!(!c.masked_preview.contains("verysecret"));
    }

    #[test]
    fn bio_dna_detection_and_revcomp() {
        let c = classifier::classify_payload("ATGGTTTACTTAA");
        assert_eq!(c.kind, "dna");
        let rc = classifier::run_deterministic_action("dna_revcomp", "ATGGTTTACTTAA");
        assert_eq!(rc, "TTAAGTAAACCAT");
    }

    #[test]
    fn url_tracker_cleaning() {
        let out = classifier::run_deterministic_action(
            "clean_url",
            "https://example.com/paper?id=42&utm_source=twitter&fbclid=999",
        );
        assert_eq!(out, "https://example.com/paper?id=42");

        let clean_c = classifier::classify_payload("https://github.com/Zach-al/dweep.git");
        assert!(clean_c.actions.is_empty());

        let dirty_c = classifier::classify_payload("https://example.com/?utm_source=x");
        assert_eq!(dirty_c.actions.len(), 1);

        let col = classifier::classify_payload("#0A84FF");
        assert_eq!(col.kind, "color");
    }

    #[test]
    fn hybrid_ranker_prefers_semantic_and_lexical_match() {
        let json = r#"[
            {"id":"1","text":"Osimertinib MET bypass resistance protocol","pinned":false,"ts":100,"vec":[0.9,0.1,0.0]},
            {"id":"2","text":"Grocery shopping milk bread","pinned":false,"ts":200,"vec":[0.0,0.1,0.9]}
        ]"#;
        let clips = search::parse_clips_json(json);
        let qv = [0.95f32, 0.05, 0.0];
        let ranked = search::rank_clips("lung resistance", &qv, &clips);
        assert!(ranked.contains("\"id\":\"1\""));
        assert!(!ranked.contains("\"id\":\"2\""));
    }

    #[test]
    fn firewall_approval_gate_roundtrip() {
        let queued = server::enqueue_test_approval("TestAgent", "shell_exec", "echo hello");
        assert!(queued.contains("intent_digest"));
        let id = search::extract_json_string(&queued, "id").unwrap();
        let polled = server::poll_agent_events();
        assert!(polled.contains(&id));
        let res = server::resolve_approval(&id, true);
        assert!(res.contains("\"approved\":true"));
    }
}
