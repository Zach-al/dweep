//! Hybrid BM25 + Apple NLEmbedding Cosine Ranker (pure Rust std).

use std::collections::HashMap;
use crate::classifier::json_escape;

#[derive(Debug, Clone)]
pub struct ClipEntry {
    pub id: String,
    pub text: String,
    pub pinned: bool,
    pub ts: i64,
    pub vec: Vec<f32>,
}

fn tokenize(s: &str) -> Vec<String> {
    s.to_ascii_lowercase()
        .split(|c: char| !c.is_alphanumeric())
        .filter(|w| !w.is_empty())
        .map(|w| w.to_string())
        .collect()
}

fn cosine(a: &[f32], b: &[f32]) -> f32 {
    if a.is_empty() || a.len() != b.len() {
        return 0.0;
    }
    let mut dot = 0.0f32;
    let mut na = 0.0f32;
    let mut nb = 0.0f32;
    for (&x, &y) in a.iter().zip(b.iter()) {
        dot += x * y;
        na += x * x;
        nb += y * y;
    }
    let denom = na.sqrt() * nb.sqrt();
    if denom > 1e-6 { (dot / denom).max(0.0) } else { 0.0 }
}

/// Parses a clean JSON array of ClipEntry objects without external serde deps.
pub fn parse_clips_json(input: &str) -> Vec<ClipEntry> {
    let mut items = Vec::new();
    let bytes = input.as_bytes();
    let mut i = 0;
    while i < bytes.len() {
        if bytes[i] == b'{' {
            if let Some((obj_str, next_i)) = extract_braced(input, i) {
                if let Some(entry) = parse_single_clip(obj_str) {
                    items.push(entry);
                }
                i = next_i;
                continue;
            }
        }
        i += 1;
    }
    items
}

fn extract_braced(s: &str, start: usize) -> Option<(&str, usize)> {
    let mut depth = 0usize;
    let mut in_str = false;
    let mut esc = false;
    for (off, ch) in s[start..].char_indices() {
        if in_str {
            if esc {
                esc = false;
            } else if ch == '\\' {
                esc = true;
            } else if ch == '"' {
                in_str = false;
            }
            continue;
        }
        match ch {
            '"' => in_str = true,
            '{' => depth += 1,
            '}' => {
                depth -= 1;
                if depth == 0 {
                    let end = start + off + 1;
                    return Some((&s[start..end], end));
                }
            }
            _ => {}
        }
    }
    None
}

pub fn extract_json_string(obj: &str, key: &str) -> Option<String> {
    let pat = format!("\"{}\"", key);
    let mut search_from = 0usize;
    while let Some(pos) = obj[search_from..].find(&pat) {
        let abs = search_from + pos + pat.len();
        let rest = obj[abs..].trim_start();
        if let Some(after_colon) = rest.strip_prefix(':') {
            let val_area = after_colon.trim_start();
            if let Some(inner) = val_area.strip_prefix('"') {
                return Some(unescape_json_str(inner));
            }
        }
        search_from = abs;
    }
    None
}

fn unescape_json_str(s: &str) -> String {
    let mut out = String::new();
    let mut chars = s.chars();
    while let Some(ch) = chars.next() {
        match ch {
            '"' => break,
            '\\' => match chars.next() {
                Some('"') => out.push('"'),
                Some('\\') => out.push('\\'),
                Some('n') => out.push('\n'),
                Some('r') => out.push('\r'),
                Some('t') => out.push('\t'),
                Some('u') => {
                    let hex: String = chars.by_ref().take(4).collect();
                    if let Ok(code) = u32::from_str_radix(&hex, 16) {
                        if let Some(uc) = char::from_u32(code) {
                            out.push(uc);
                        }
                    }
                }
                Some(o) => out.push(o),
                None => break,
            },
            c => out.push(c),
        }
    }
    out
}

fn extract_json_bool(obj: &str, key: &str) -> bool {
    let pat = format!("\"{}\"", key);
    if let Some(pos) = obj.find(&pat) {
        let rest = obj[pos + pat.len()..].trim_start();
        if let Some(after) = rest.strip_prefix(':') {
            return after.trim_start().starts_with("true");
        }
    }
    false
}

fn extract_json_i64(obj: &str, key: &str) -> i64 {
    let pat = format!("\"{}\"", key);
    if let Some(pos) = obj.find(&pat) {
        let rest = obj[pos + pat.len()..].trim_start();
        if let Some(after) = rest.strip_prefix(':') {
            let num: String = after
                .trim_start()
                .chars()
                .take_while(|c| c.is_ascii_digit() || *c == '-')
                .collect();
            return num.parse().unwrap_or(0);
        }
    }
    0
}

fn extract_json_vec(obj: &str, key: &str) -> Vec<f32> {
    let pat = format!("\"{}\"", key);
    if let Some(pos) = obj.find(&pat) {
        let rest = obj[pos + pat.len()..].trim_start();
        if let Some(after) = rest.strip_prefix(':') {
            let arr_area = after.trim_start();
            if let Some(inner) = arr_area.strip_prefix('[') {
                if let Some(end) = inner.find(']') {
                    return inner[..end]
                        .split(',')
                        .filter_map(|x| x.trim().parse::<f32>().ok())
                        .collect();
                }
            }
        }
    }
    Vec::new()
}

fn parse_single_clip(obj: &str) -> Option<ClipEntry> {
    let id = extract_json_string(obj, "id")?;
    let text = extract_json_string(obj, "text").unwrap_or_default();
    let pinned = extract_json_bool(obj, "pinned");
    let ts = extract_json_i64(obj, "ts");
    let vec = extract_json_vec(obj, "vec");
    Some(ClipEntry { id, text, pinned, ts, vec })
}

pub fn rank_clips(query: &str, query_vec: &[f32], clips: &[ClipEntry]) -> String {
    let q = query.trim();
    if q.is_empty() {
        let mut ordered: Vec<&ClipEntry> = clips.iter().collect();
        ordered.sort_by(|a, b| b.pinned.cmp(&a.pinned).then_with(|| b.ts.cmp(&a.ts)));
        let rows: Vec<String> = ordered
            .into_iter()
            .map(|c| format!("{{\"id\":{},\"score\":1.0}}", json_escape(&c.id)))
            .collect();
        return format!("[{}]", rows.join(","));
    }

    let q_terms = tokenize(q);
    let q_lower = q.to_ascii_lowercase();
    let n_docs = clips.len().max(1) as f64;
    let doc_tokens: Vec<Vec<String>> = clips.iter().map(|c| tokenize(&c.text)).collect();
    let avgdl = (doc_tokens.iter().map(|t| t.len()).sum::<usize>() as f64 / n_docs).max(1.0);

    let mut df: HashMap<&str, usize> = HashMap::new();
    for term in &q_terms {
        let cnt = doc_tokens.iter().filter(|dt| dt.iter().any(|w| w == term)).count();
        df.insert(term.as_str(), cnt);
    }

    let mut scored: Vec<(&ClipEntry, f64)> = Vec::with_capacity(clips.len());
    for (idx, clip) in clips.iter().enumerate() {
        let dt = &doc_tokens[idx];
        let dl = dt.len() as f64;
        let mut bm25 = 0.0;
        let k1 = 1.5;
        let b = 0.75;
        for term in &q_terms {
            let tf = dt.iter().filter(|w| *w == term).count() as f64;
            if tf > 0.0 {
                let d = *df.get(term.as_str()).unwrap_or(&0) as f64;
                let idf = ((n_docs - d + 0.5) / (d + 0.5) + 1.0).ln();
                bm25 += idf * (tf * (k1 + 1.0)) / (tf + k1 * (1.0 - b + b * (dl / avgdl)));
            }
        }
        // Normalize BM25 roughly to [0, 1] and add substring bonus
        let substr_bonus = if clip.text.to_ascii_lowercase().contains(&q_lower) { 0.45 } else { 0.0 };
        let lex_score = (bm25 / (bm25 + 2.0) + substr_bonus).min(1.0);
        let sem_score = cosine(query_vec, &clip.vec) as f64;
        let pin_bonus = if clip.pinned { 0.05 } else { 0.0 };
        let total = if !query_vec.is_empty() && !clip.vec.is_empty() {
            0.58 * sem_score + 0.42 * lex_score + pin_bonus
        } else {
            lex_score + pin_bonus
        };
        if total > 0.08 || substr_bonus > 0.0 {
            scored.push((clip, total));
        }
    }

    scored.sort_by(|a, b| b.1.partial_cmp(&a.1).unwrap_or(std::cmp::Ordering::Equal));
    let rows: Vec<String> = scored
        .into_iter()
        .map(|(c, sc)| format!("{{\"id\":{},\"score\":{:.4}}}", json_escape(&c.id), sc))
        .collect();
    format!("[{}]", rows.join(","))
}
