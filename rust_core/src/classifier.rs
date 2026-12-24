//! Minimal zero-dependency JSON parser/encoder helpers + deterministic
//! Intent Classifier, Shannon-Entropy Secret Shield, and Bioinformatics/Dev actions.

pub fn json_escape(s: &str) -> String {
    let mut out = String::with_capacity(s.len() + 2);
    out.push('"');
    for ch in s.chars() {
        match ch {
            '"' => out.push_str("\\\""),
            '\\' => out.push_str("\\\\"),
            '\n' => out.push_str("\\n"),
            '\r' => out.push_str("\\r"),
            '\t' => out.push_str("\\t"),
            c if (c as u32) < 0x20 => out.push_str(&format!("\\u{:04x}", c as u32)),
            c => out.push(c),
        }
    }
    out.push('"');
    out
}

/// Computes Shannon entropy in bits/char for a single token.
pub fn shannon_entropy(s: &str) -> f64 {
    if s.is_empty() {
        return 0.0;
    }
    let mut counts = [0usize; 256];
    let bytes = s.as_bytes();
    for &b in bytes {
        counts[b as usize] += 1;
    }
    let len = bytes.len() as f64;
    let mut ent = 0.0;
    for &c in &counts {
        if c > 0 {
            let p = c as f64 / len;
            ent -= p * p.log2();
        }
    }
    ent
}

#[derive(Debug, PartialEq)]
pub struct Classification {
    pub kind: &'static str,
    pub is_secret: bool,
    pub masked_preview: String,
    pub summary: String,
    pub actions: Vec<(&'static str, &'static str)>,
}

fn mask_token(raw: &str) -> String {
    let trimmed = raw.trim();
    let chars: Vec<char> = trimmed.chars().collect();
    if chars.len() <= 8 {
        return "••••••••".to_string();
    }
    let prefix: String = chars.iter().take(6).collect();
    let suffix: String = chars.iter().rev().take(3).collect::<Vec<_>>().into_iter().rev().collect();
    format!("{}••••••{}", prefix, suffix)
}

fn looks_like_secret(text: &str) -> Option<&'static str> {
    let t = text.trim();
    if t.contains("-----BEGIN ") && t.contains("PRIVATE KEY-----") {
        return Some("Private PEM Key");
    }
    let prefixes = [
        ("sk-ant-", "Anthropic API Key"),
        ("sk-proj-", "OpenAI API Key"),
        ("sk-", "API Secret Key"),
        ("AIza", "Google API Key"),
        ("ghp_", "GitHub Personal Token"),
        ("gho_", "GitHub OAuth Token"),
        ("github_pat_", "GitHub Fine-Grained PAT"),
        ("AKIA", "AWS Access Key ID"),
        ("xoxb-", "Slack Bot Token"),
        ("xoxp-", "Slack User Token"),
        ("Bearer ", "Bearer Auth Token"),
    ];
    for (p, label) in prefixes {
        if t.contains(p) && t.len() >= 18 {
            return Some(label);
        }
    }
    // Check single-line high-entropy secret-like string (no whitespace, len >= 28, mixed classes, not URL/sequence)
    if !t.contains(char::is_whitespace)
        && t.len() >= 28
        && !t.starts_with("http://")
        && !t.starts_with("https://")
        && !t.starts_with('/')
        && !is_dna_sequence(t)
    {
        let ent = shannon_entropy(t);
        let has_digit = t.bytes().any(|b| b.is_ascii_digit());
        let has_upper = t.bytes().any(|b| b.is_ascii_uppercase());
        let has_lower = t.bytes().any(|b| b.is_ascii_lowercase());
        if ent >= 4.1 && has_digit && has_upper && has_lower {
            return Some("High-Entropy Credential");
        }
    }
    None
}

fn strip_fasta(text: &str) -> String {
    text.lines()
        .filter(|l| !l.trim_start().starts_with('>'))
        .collect::<Vec<_>>()
        .join("")
        .chars()
        .filter(|c| !c.is_whitespace())
        .collect()
}

fn is_dna_sequence(text: &str) -> bool {
    let cleaned = strip_fasta(text);
    if cleaned.len() < 10 {
        return false;
    }
    let upper = cleaned.to_ascii_uppercase();
    upper.bytes().all(|b| matches!(b, b'A' | b'C' | b'G' | b'T' | b'U' | b'N'))
}

fn is_protein_sequence(text: &str) -> bool {
    let t = text.trim();
    let has_fasta = t.starts_with('>');
    let cleaned = strip_fasta(t);
    if cleaned.len() < (if has_fasta { 10 } else { 20 }) {
        return false;
    }
    let upper = cleaned.to_ascii_uppercase();
    let valid_aa = upper.bytes().all(|b| {
        matches!(
            b,
            b'A' | b'C' | b'D' | b'E' | b'F' | b'G' | b'H' | b'I' | b'K' | b'L'
                | b'M' | b'N' | b'P' | b'Q' | b'R' | b'S' | b'T' | b'V' | b'W' | b'Y'
        )
    });
    // Must not be plain English lowercase word-only or already DNA
    let has_non_dna = upper.bytes().any(|b| !matches!(b, b'A' | b'C' | b'G' | b'T' | b'U' | b'N'));
    let upper_ratio = cleaned.bytes().filter(|b| b.is_ascii_uppercase()).count() as f64 / cleaned.len() as f64;
    valid_aa && has_non_dna && (has_fasta || upper_ratio > 0.85)
}

fn looks_like_smiles(text: &str) -> bool {
    let t = text.trim();
    if t.is_empty() || t.contains(char::is_whitespace) || t.len() < 8 || t.len() > 220 {
        return false;
    }
    if t.starts_with("http") || t.starts_with('/') {
        return false;
    }
    let has_chem = t.contains('(') && t.contains(')') && (t.contains('=') || t.contains('#') || t.contains('[') || t.contains("c1") || t.contains("C1"));
    let allowed = t.bytes().all(|b| {
        matches!(
            b,
            b'A'..=b'Z' | b'a'..=b'z' | b'0'..=b'9' | b'(' | b')' | b'[' | b']' | b'=' | b'#' | b'@' | b'+' | b'-' | b'/' | b'\\' | b'.' | b'%'
        )
    });
    has_chem && allowed
}

pub fn classify_payload(text: &str) -> Classification {
    let t = text.trim();
    if t.is_empty() {
        return Classification {
            kind: "empty",
            is_secret: false,
            masked_preview: String::new(),
            summary: "Empty payload".to_string(),
            actions: vec![],
        };
    }

    if let Some(secret_kind) = looks_like_secret(t) {
        return Classification {
            kind: "secret",
            is_secret: true,
            masked_preview: mask_token(t),
            summary: format!("Secret Shield: {} masked locally", secret_kind),
            actions: vec![],
        };
    }

    if t.starts_with("http://") || t.starts_with("https://") {
        let lower = t.to_ascii_lowercase();
        let has_track = lower.contains("utm_")
            || lower.contains("fbclid=")
            || lower.contains("gclid=")
            || lower.contains("mc_cid=")
            || lower.contains("?si=")
            || lower.contains("&si=");
        let actions = if has_track {
            vec![("clean_url", "Clean Link")]
        } else {
            vec![]
        };
        return Classification {
            kind: "url",
            is_secret: false,
            masked_preview: t.chars().take(120).collect(),
            summary: if has_track { "URL with tracking parameters".to_string() } else { "Web URL".to_string() },
            actions,
        };
    }

    if t.starts_with('#') && (t.len() == 7 || t.len() == 4) && t[1..].bytes().all(|b| b.is_ascii_hexdigit()) {
        return Classification {
            kind: "color",
            is_secret: false,
            masked_preview: t.to_ascii_uppercase(),
            summary: format!("Hex Color {}", t.to_ascii_uppercase()),
            actions: vec![],
        };
    }

    if (t.starts_with('{') && t.ends_with('}')) || (t.starts_with('[') && t.ends_with(']')) {
        return Classification {
            kind: "json",
            is_secret: false,
            masked_preview: t.chars().take(120).collect(),
            summary: format!("JSON data ({} chars)", t.len()),
            actions: vec![("format_json", "Pretty Format JSON"), ("minify_json", "Minify JSON")],
        };
    }

    if is_dna_sequence(t) {
        let dna = strip_fasta(t).to_ascii_uppercase();
        let gc = dna.bytes().filter(|&b| b == b'G' || b == b'C').count();
        let gc_pct = (gc as f64 / dna.len() as f64) * 100.0;
        return Classification {
            kind: "dna",
            is_secret: false,
            masked_preview: dna.chars().take(60).collect(),
            summary: format!("DNA/RNA ({} nt, {:.1}% GC)", dna.len(), gc_pct),
            actions: vec![("dna_revcomp", "Copy Rev-Complement"), ("dna_stats", "Detailed Bio Stats")],
        };
    }

    if is_protein_sequence(t) {
        let prot = strip_fasta(t).to_ascii_uppercase();
        let pos = prot.bytes().filter(|&b| b == b'R' || b == b'K').count();
        let neg = prot.bytes().filter(|&b| b == b'D' || b == b'E').count();
        return Classification {
            kind: "protein",
            is_secret: false,
            masked_preview: prot.chars().take(60).collect(),
            summary: format!("Protein ({} aa | +{} / -{} charged)", prot.len(), pos, neg),
            actions: vec![("protein_stats", "Biophysical Summary")],
        };
    }

    if looks_like_smiles(t) {
        return Classification {
            kind: "smiles",
            is_secret: false,
            masked_preview: t.chars().take(80).collect(),
            summary: format!("Chemical SMILES ({} chars)", t.len()),
            actions: vec![("smiles_stats", "Atom & Ring Count")],
        };
    }

    if t.starts_with('/') && !t.contains('\n') {
        return Classification {
            kind: "path",
            is_secret: false,
            masked_preview: t.chars().take(120).collect(),
            summary: "macOS File Path".to_string(),
            actions: vec![("trim_whitespace", "Trim Path")],
        };
    }

    if t.contains("Traceback") || t.contains("error:") || t.contains("Exception") {
        return Classification {
            kind: "error",
            is_secret: false,
            masked_preview: t.lines().next().unwrap_or("").chars().take(120).collect(),
            summary: format!("Error / Stack Trace ({} lines)", t.lines().count()),
            actions: vec![("first_line", "Copy Error Headline")],
        };
    }

    let words = t.split_whitespace().count();
    Classification {
        kind: "text",
        is_secret: false,
        masked_preview: t.chars().take(120).collect(),
        summary: format!("Text ({} words, {} chars)", words, t.len()),
        actions: vec![("trim_whitespace", "Clean Whitespace"), ("lowercase", "lowercase")],
    }
}

pub fn classification_to_json(c: &Classification) -> String {
    let acts: Vec<String> = c
        .actions
        .iter()
        .map(|(id, label)| format!("{{\"id\":{},\"label\":{}}}", json_escape(id), json_escape(label)))
        .collect();
    format!(
        "{{\"kind\":{},\"is_secret\":{},\"masked_preview\":{},\"summary\":{},\"actions\":[{}]}}",
        json_escape(c.kind),
        c.is_secret,
        json_escape(&c.masked_preview),
        json_escape(&c.summary),
        acts.join(",")
    )
}

pub fn run_deterministic_action(action: &str, text: &str) -> String {
    let t = text.trim();
    match action {
        "clean_url" => {
            if let Some((base, query)) = t.split_once('?') {
                let kept: Vec<&str> = query
                    .split('&')
                    .filter(|kv| {
                        let k = kv.split('=').next().unwrap_or("").to_ascii_lowercase();
                        !k.starts_with("utm_") && k != "fbclid" && k != "gclid" && k != "mc_cid" && k != "mc_eid" && k != "si"
                    })
                    .collect();
                if kept.is_empty() {
                    base.to_string()
                } else {
                    format!("{}?{}", base, kept.join("&"))
                }
            } else {
                t.to_string()
            }
        }
        "dna_revcomp" => {
            let seq = strip_fasta(t).to_ascii_uppercase();
            seq.chars()
                .rev()
                .map(|c| match c {
                    'A' => 'T',
                    'T' | 'U' => 'A',
                    'C' => 'G',
                    'G' => 'C',
                    _ => 'N',
                })
                .collect()
        }
        "dna_stats" => {
            let seq = strip_fasta(t).to_ascii_uppercase();
            let a = seq.bytes().filter(|&b| b == b'A').count();
            let c = seq.bytes().filter(|&b| b == b'C').count();
            let g = seq.bytes().filter(|&b| b == b'G').count();
            let tu = seq.bytes().filter(|&b| b == b'T' || b == b'U').count();
            let len = seq.len().max(1);
            let gc_pct = ((g + c) as f64 / len as f64) * 100.0;
            format!("Length: {} nt | A:{} C:{} G:{} T/U:{} | GC: {:.2}%", seq.len(), a, c, g, tu, gc_pct)
        }
        "protein_stats" => {
            let prot = strip_fasta(t).to_ascii_uppercase();
            let pos = prot.bytes().filter(|&b| b == b'R' || b == b'K').count();
            let neg = prot.bytes().filter(|&b| b == b'D' || b == b'E').count();
            let hydro = prot.bytes().filter(|&b| matches!(b, b'I' | b'V' | b'L' | b'F' | b'A' | b'M' | b'W')).count();
            let len = prot.len().max(1) as f64;
            format!(
                "Length: {} aa | Arg+Lys: {} ({:.1}%) | Asp+Glu: {} ({:.1}%) | Hydrophobic: {:.1}%",
                prot.len(),
                pos,
                pos as f64 / len * 100.0,
                neg,
                neg as f64 / len * 100.0,
                hydro as f64 / len * 100.0
            )
        }
        "smiles_stats" => {
            let heavy = t.bytes().filter(|b| matches!(b, b'C' | b'N' | b'O' | b'S' | b'P' | b'F' | b'B' | b'I' | b'c' | b'n' | b'o' | b's')).count();
            let aromatic = t.bytes().filter(|b| matches!(b, b'c' | b'n' | b'o' | b's')).count();
            let h_donors = t.bytes().filter(|&b| b == b'N' || b == b'O').count();
            format!("SMILES: {} chars | Est. heavy atoms: ~{} | Aromatic ring atoms: {} | N/O heteroatoms: {}", t.len(), heavy, aromatic, h_donors)
        }
        "format_json" => pretty_json(t),
        "minify_json" => t.lines().map(|l| l.trim()).collect::<Vec<_>>().join(" "),
        "first_line" => t.lines().next().unwrap_or("").trim().to_string(),
        "trim_whitespace" => t.split_whitespace().collect::<Vec<_>>().join(" "),
        "lowercase" => t.to_ascii_lowercase(),
        _ => t.to_string(),
    }
}

fn pretty_json(raw: &str) -> String {
    let mut out = String::with_capacity(raw.len() + 32);
    let mut indent = 0usize;
    let mut in_str = false;
    let mut esc = false;
    for ch in raw.chars() {
        if in_str {
            out.push(ch);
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
            '"' => {
                in_str = true;
                out.push(ch);
            }
            '{' | '[' => {
                out.push(ch);
                indent += 2;
                out.push('\n');
                out.extend(std::iter::repeat(' ').take(indent));
            }
            '}' | ']' => {
                indent = indent.saturating_sub(2);
                out.push('\n');
                out.extend(std::iter::repeat(' ').take(indent));
                out.push(ch);
            }
            ',' => {
                out.push(ch);
                out.push('\n');
                out.extend(std::iter::repeat(' ').take(indent));
            }
            ':' => out.push_str(": "),
            c if c.is_whitespace() => {}
            c => out.push(c),
        }
    }
    out
}
