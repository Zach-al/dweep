//! Embedded Pure-Rust HTTP LAN File-Drop Server + Unix Domain Socket Agent Firewall Sentinel.

use std::collections::VecDeque;
use std::fs::{self, File};
use std::io::{BufRead, BufReader, Read, Write};
use std::net::{TcpListener, TcpStream};
use std::os::unix::net::{UnixListener, UnixStream};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex, OnceLock};
use std::thread;
use std::time::{SystemTime, UNIX_EPOCH};

use crate::classifier::json_escape;
use crate::search::extract_json_string;
use crate::sha256::sha256_hex;

struct DropState {
    stop_flag: Arc<AtomicBool>,
}

static DROP_STATE: OnceLock<Mutex<Option<DropState>>> = OnceLock::new();

fn drop_lock() -> &'static Mutex<Option<DropState>> {
    DROP_STATE.get_or_init(|| Mutex::new(None))
}

fn now_epoch_ms() -> u128 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_millis())
        .unwrap_or(0)
}

fn parse_string_array(raw: &str) -> Vec<String> {
    let mut out = Vec::new();
    let mut in_str = false;
    let mut esc = false;
    let mut cur = String::new();
    for ch in raw.chars() {
        if in_str {
            if esc {
                cur.push(ch);
                esc = false;
            } else if ch == '\\' {
                esc = true;
            } else if ch == '"' {
                in_str = false;
                out.push(std::mem::take(&mut cur));
            } else {
                cur.push(ch);
            }
        } else if ch == '"' {
            in_str = true;
        }
    }
    out
}

pub fn start_file_drop(paths_json: &str) -> String {
    stop_file_drop();
    let paths: Vec<PathBuf> = parse_string_array(paths_json)
        .into_iter()
        .map(PathBuf::from)
        .filter(|p| p.is_file())
        .collect();
    if paths.is_empty() {
        return "{\"error\":\"No valid files provided\"}".to_string();
    }

    let listener = match TcpListener::bind("0.0.0.0:0") {
        Ok(l) => l,
        Err(e) => return format!("{{\"error\":{}}}", json_escape(&e.to_string())),
    };
    let port = listener.local_addr().map(|a| a.port()).unwrap_or(0);
    let _ = listener.set_nonblocking(true);

    let seed = format!("dweep-drop-{}-{}", now_epoch_ms(), paths.len());
    let token = sha256_hex(seed.as_bytes())[..16].to_string();
    let stop_flag = Arc::new(AtomicBool::new(false));
    let shared_files = Arc::new(paths.clone());
    let tok_clone = token.clone();
    let flag_clone = stop_flag.clone();

    thread::spawn(move || {
        while !flag_clone.load(Ordering::Relaxed) {
            match listener.accept() {
                Ok((stream, _)) => {
                    let f = shared_files.clone();
                    let t = tok_clone.clone();
                    thread::spawn(move || handle_http_client(stream, &t, &f));
                }
                Err(ref e) if e.kind() == std::io::ErrorKind::WouldBlock => {
                    thread::sleep(std::time::Duration::from_millis(45));
                }
                Err(_) => break,
            }
        }
    });

    let names: Vec<String> = paths
        .iter()
        .filter_map(|p| p.file_name().and_then(|n| n.to_str()))
        .map(json_escape)
        .collect();

    if let Ok(mut guard) = drop_lock().lock() {
        *guard = Some(DropState { stop_flag });
    }

    format!(
        "{{\"port\":{},\"token\":{},\"files\":[{}]}}",
        port,
        json_escape(&token),
        names.join(",")
    )
}

pub fn stop_file_drop() {
    if let Ok(mut guard) = drop_lock().lock() {
        if let Some(st) = guard.take() {
            st.stop_flag.store(true, Ordering::Relaxed);
        }
    }
}

fn handle_http_client(mut stream: TcpStream, token: &str, files: &[PathBuf]) {
    let mut reader = BufReader::new(stream.try_clone().unwrap_or_else(|_| stream.try_clone().unwrap()));
    let mut req_line = String::new();
    if reader.read_line(&mut req_line).is_err() {
        return;
    }
    let path = req_line.split_whitespace().nth(1).unwrap_or("/");
    let prefix = format!("/drop/{}", token);
    if !path.starts_with(&prefix) {
        let _ = stream.write_all(b"HTTP/1.1 404 Not Found\r\nContent-Length: 9\r\nConnection: close\r\n\r\nNot Found");
        return;
    }
    let sub = &path[prefix.len()..];
    if sub.is_empty() || sub == "/" {
        if files.len() == 1 {
            serve_file(&mut stream, &files[0]);
        } else {
            serve_index(&mut stream, token, files);
        }
        return;
    }
    if let Some(idx_str) = sub.strip_prefix("/file/") {
        let idx_part = idx_str.split('/').next().unwrap_or("");
        if let Ok(idx) = idx_part.parse::<usize>() {
            if let Some(f) = files.get(idx) {
                serve_file(&mut stream, f);
                return;
            }
        }
    }
    let _ = stream.write_all(b"HTTP/1.1 404 Not Found\r\nContent-Length: 9\r\nConnection: close\r\n\r\nNot Found");
}

fn serve_index(stream: &mut TcpStream, token: &str, files: &[PathBuf]) {
    let mut list_html = String::new();
    for (idx, p) in files.iter().enumerate() {
        let name = p.file_name().and_then(|s| s.to_str()).unwrap_or("file");
        let sz = fs::metadata(p).map(|m| m.len()).unwrap_or(0);
        list_html.push_str(&format!(
            "<li><a href=\"/drop/{}/file/{}/{}\">{}</a> ({:.1} KB)</li>",
            token, idx, name, name, sz as f64 / 1024.0
        ));
    }
    let body = format!(
        "<!doctype html><html><head><meta name='viewport' content='width=device-width,initial-scale=1'><title>Dweep LAN Drop</title><style>body{{font-family:-apple-system,sans-serif;background:#0b0c10;color:#fff;padding:24px}}a{{color:#4cc9f0;font-weight:600;text-decoration:none}}li{{margin:12px 0;background:#161822;padding:12px;border-radius:10px;list-style:none}}</style></head><body><h2>Dweep Instant Drop</h2><ul>{}</ul></body></html>",
        list_html
    );
    let hdr = format!(
        "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: {}\r\nConnection: close\r\n\r\n",
        body.len()
    );
    let _ = stream.write_all(hdr.as_bytes());
    let _ = stream.write_all(body.as_bytes());
}

fn serve_file(stream: &mut TcpStream, path: &Path) {
    let Ok(mut f) = File::open(path) else {
        let _ = stream.write_all(b"HTTP/1.1 404 Not Found\r\nContent-Length: 9\r\nConnection: close\r\n\r\nNot Found");
        return;
    };
    let size = f.metadata().map(|m| m.len()).unwrap_or(0);
    let name = path
        .file_name()
        .and_then(|n| n.to_str())
        .unwrap_or("download.bin")
        .replace('"', "");
    let hdr = format!(
        "HTTP/1.1 200 OK\r\nContent-Type: application/octet-stream\r\nContent-Disposition: attachment; filename=\"{}\"\r\nContent-Length: {}\r\nConnection: close\r\n\r\n",
        name, size
    );
    if stream.write_all(hdr.as_bytes()).is_err() {
        return;
    }
    let mut buf = [0u8; 65536];
    loop {
        match f.read(&mut buf) {
            Ok(0) => break,
            Ok(n) => {
                if stream.write_all(&buf[..n]).is_err() {
                    break;
                }
            }
            Err(_) => break,
        }
    }
}

// =========================================================================
// Local Agent IPC & Unix Domain Socket Sentinel
// =========================================================================

#[derive(Clone, Debug)]
pub struct AgentStatus {
    pub agent: String,
    pub state: String,
    pub detail: String,
    pub ts_ms: u128,
}

#[derive(Clone, Debug)]
pub struct ApprovalRequest {
    pub id: String,
    pub agent: String,
    pub action: String,
    pub payload_preview: String,
    pub intent_digest: String,
    pub ts_ms: u128,
}

struct AgentHub {
    statuses: VecDeque<AgentStatus>,
    pending: Vec<ApprovalRequest>,
    decisions: Vec<(String, bool, String)>, // (req_id, approved, digest)
    running: bool,
}

static AGENT_HUB: OnceLock<Mutex<AgentHub>> = OnceLock::new();

fn hub() -> &'static Mutex<AgentHub> {
    AGENT_HUB.get_or_init(|| {
        Mutex::new(AgentHub {
            statuses: VecDeque::with_capacity(16),
            pending: Vec::new(),
            decisions: Vec::new(),
            running: false,
        })
    })
}

pub fn start_agent_socket(socket_path: &str) -> String {
    let p = PathBuf::from(socket_path);
    if let Some(parent) = p.parent() {
        let _ = fs::create_dir_all(parent);
    }
    if p.exists() {
        let _ = fs::remove_file(&p);
    }

    if let Ok(mut g) = hub().lock() {
        if g.running {
            return format!("{{\"socket\":{}}}", json_escape(socket_path));
        }
        g.running = true;
    }

    let listener = match UnixListener::bind(&p) {
        Ok(l) => l,
        Err(e) => {
            if let Ok(mut g) = hub().lock() {
                g.running = false;
            }
            return format!("{{\"error\":{}}}", json_escape(&e.to_string()));
        }
    };
    let path_copy = socket_path.to_string();
    thread::spawn(move || {
        for conn in listener.incoming() {
            if let Ok(stream) = conn {
                thread::spawn(move || handle_agent_conn(stream));
            }
        }
    });

    format!("{{\"socket\":{}}}", json_escape(&path_copy))
}

fn handle_agent_conn(mut stream: UnixStream) {
    let mut line = String::new();
    let mut reader = BufReader::new(stream.try_clone().unwrap());
    if reader.read_line(&mut line).is_err() {
        return;
    }
    let msg_type = extract_json_string(&line, "type").unwrap_or_default();
    let agent = extract_json_string(&line, "agent").unwrap_or_else(|| "Agent".to_string());

    if msg_type == "status" {
        let state = extract_json_string(&line, "state").unwrap_or_else(|| "active".to_string());
        let detail = extract_json_string(&line, "detail").unwrap_or_default();
        if let Ok(mut g) = hub().lock() {
            g.statuses.retain(|s| s.agent != agent);
            g.statuses.push_front(AgentStatus {
                agent,
                state,
                detail,
                ts_ms: now_epoch_ms(),
            });
            while g.statuses.len() > 8 {
                g.statuses.pop_back();
            }
        }
        let _ = stream.write_all(b"{\"ok\":true}\n");
        return;
    }

    if msg_type == "request_approval" {
        let action = extract_json_string(&line, "action").unwrap_or_else(|| "tool_call".to_string());
        let payload = extract_json_string(&line, "payload").unwrap_or_default();
        let ts = now_epoch_ms();
        let req_id = extract_json_string(&line, "id").unwrap_or_else(|| format!("req-{}", ts));
        let digest = sha256_hex(format!("{}|{}|{}", agent, action, payload).as_bytes());
        let preview: String = payload.chars().take(180).collect();

        if let Ok(mut g) = hub().lock() {
            g.pending.push(ApprovalRequest {
                id: req_id.clone(),
                agent,
                action,
                payload_preview: preview,
                intent_digest: digest.clone(),
                ts_ms: ts,
            });
        }

        // Block client briefly waiting for human approval in the MacBook Notch (max 45s)
        for _ in 0..450 {
            if let Ok(mut g) = hub().lock() {
                if let Some(pos) = g.decisions.iter().position(|d| d.0 == req_id) {
                    let (_, ok, dig) = g.decisions.remove(pos);
                    let resp = format!("{{\"approved\":{},\"intent_digest\":{}}}\n", ok, json_escape(&dig));
                    let _ = stream.write_all(resp.as_bytes());
                    return;
                }
            }
            thread::sleep(std::time::Duration::from_millis(100));
        }
        // Fail-closed timeout
        if let Ok(mut g) = hub().lock() {
            g.pending.retain(|r| r.id != req_id);
        }
        let resp = format!("{{\"approved\":false,\"reason\":\"timeout_fail_closed\",\"intent_digest\":{}}}\n", json_escape(&digest));
        let _ = stream.write_all(resp.as_bytes());
    }
}

pub fn enqueue_test_approval(agent: &str, action: &str, payload: &str) -> String {
    let ts = now_epoch_ms();
    let req_id = format!("demo-{}", ts);
    let digest = sha256_hex(format!("{}|{}|{}", agent, action, payload).as_bytes());
    let req = ApprovalRequest {
        id: req_id.clone(),
        agent: agent.to_string(),
        action: action.to_string(),
        payload_preview: payload.chars().take(180).collect(),
        intent_digest: digest.clone(),
        ts_ms: ts,
    };
    if let Ok(mut g) = hub().lock() {
        g.pending.push(req);
    }
    format!("{{\"id\":{},\"intent_digest\":{}}}", json_escape(&req_id), json_escape(&digest))
}

pub fn poll_agent_events() -> String {
    let Ok(g) = hub().lock() else {
        return "{\"statuses\":[],\"pending_approvals\":[]}".to_string();
    };
    let stats: Vec<String> = g
        .statuses
        .iter()
        .map(|s| {
            format!(
                "{{\"agent\":{},\"state\":{},\"detail\":{},\"ts_ms\":{}}}",
                json_escape(&s.agent),
                json_escape(&s.state),
                json_escape(&s.detail),
                s.ts_ms
            )
        })
        .collect();
    let pends: Vec<String> = g
        .pending
        .iter()
        .map(|p| {
            format!(
                "{{\"id\":{},\"agent\":{},\"action\":{},\"payload\":{},\"digest\":{}}}",
                json_escape(&p.id),
                json_escape(&p.agent),
                json_escape(&p.action),
                json_escape(&p.payload_preview),
                json_escape(&p.intent_digest)
            )
        })
        .collect();
    format!("{{\"statuses\":[{}],\"pending_approvals\":[{}]}}", stats.join(","), pends.join(","))
}

pub fn resolve_approval(req_id: &str, approved: bool) -> String {
    let Ok(mut g) = hub().lock() else {
        return "{\"ok\":false}".to_string();
    };
    if let Some(pos) = g.pending.iter().position(|r| r.id == req_id) {
        let req = g.pending.remove(pos);
        g.decisions.push((req.id.clone(), approved, req.intent_digest.clone()));
        g.statuses.push_front(AgentStatus {
            agent: req.agent,
            state: if approved { "approved".to_string() } else { "blocked".to_string() },
            detail: format!("{} [{}]", req.action, &req.intent_digest[..12]),
            ts_ms: now_epoch_ms(),
        });
        while g.statuses.len() > 8 {
            g.statuses.pop_back();
        }
        return format!(
            "{{\"ok\":true,\"approved\":{},\"intent_digest\":{}}}",
            approved,
            json_escape(&req.intent_digest)
        );
    }
    "{\"ok\":false,\"error\":\"not_found\"}".to_string()
}
