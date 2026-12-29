use pinyin::ToPinyin;
use std::collections::HashMap;
use std::sync::{LazyLock, RwLock};

#[derive(Debug, Clone)]
pub struct NameForms {
    pub initials: String,
    pub full: String,
    pub syllables: Vec<String>,
}

const CACHE_LIMIT: usize = 8_000;
static CACHE: LazyLock<RwLock<HashMap<String, NameForms>>> = LazyLock::new(|| RwLock::new(HashMap::new()));

pub fn name_forms(text: &str) -> NameForms {
    if let Ok(guard) = CACHE.read()
        && let Some(hit) = guard.get(text)
    {
        return hit.clone();
    }

    let mut initials = String::new();
    let mut full = String::new();
    let mut syllables = Vec::new();
    let mut latin_buf = String::new();

    let flush_latin = |buf: &mut String, initials: &mut String, full: &mut String, syllables: &mut Vec<String>| {
        if buf.is_empty() {
            return;
        }
        let low = buf.to_lowercase();
        if let Some(first) = low.chars().next() {
            initials.push(first);
        }
        full.push_str(&low);
        syllables.push(low);
        buf.clear();
    };

    for ch in text.chars() {
        if let Some(py) = ch.to_pinyin() {
            flush_latin(&mut latin_buf, &mut initials, &mut full, &mut syllables);
            let plain = py.plain().to_lowercase();
            if let Some(first) = plain.chars().next() {
                initials.push(first);
            }
            full.push_str(&plain);
            syllables.push(plain);
        } else if ch.is_ascii_alphanumeric() {
            latin_buf.push(ch);
        } else {
            flush_latin(&mut latin_buf, &mut initials, &mut full, &mut syllables);
        }
    }
    flush_latin(&mut latin_buf, &mut initials, &mut full, &mut syllables);

    let forms = NameForms {
        initials,
        full,
        syllables,
    };

    if let Ok(mut guard) = CACHE.write() {
        if guard.len() >= CACHE_LIMIT {
            guard.clear();
        }
        guard.insert(text.to_string(), forms.clone());
    }
    forms
}

/// Score a lowercase non-empty query against a display name, optional English name,
/// email, and department. Higher is better; `None` means no match.
pub fn match_score(
    query_lower: &str,
    name: &str,
    en_name: Option<&str>,
    email: Option<&str>,
    department: Option<&str>,
) -> Option<i32> {
    if query_lower.is_empty() {
        return Some(0);
    }

    let name_lower = name.to_lowercase();
    if name_lower == query_lower {
        return Some(100);
    }
    if let Some(pos) = name_lower.find(query_lower) {
        let penalty = (pos.min(35)) as i32;
        return Some(96 - penalty);
    }

    if let Some(en) = en_name {
        let low = en.to_lowercase();
        if low == query_lower {
            return Some(95);
        }
        if low.starts_with(query_lower) {
            return Some(92);
        }
        if low.contains(query_lower) {
            return Some(86);
        }
    }

    if let Some(mail) = email {
        let low = mail.to_lowercase();
        if low.starts_with(query_lower) {
            return Some(88);
        }
        if low.contains(query_lower) {
            return Some(82);
        }
    }

    let forms = name_forms(name);
    if forms.initials == query_lower {
        return Some(85);
    }
    if forms.initials.starts_with(query_lower) {
        return Some(80);
    }
    if forms.initials.contains(query_lower) {
        return Some(65);
    }
    if forms.full == query_lower {
        return Some(78);
    }
    if forms.full.starts_with(query_lower) {
        return Some(70);
    }
    if forms.full.contains(query_lower) {
        return Some(55);
    }
    if forms.syllables.iter().any(|s| s.starts_with(query_lower)) {
        return Some(45);
    }

    // Syllable-prefix subsequence match (e.g. "lxm" or "lxiaom" -> 李小明)
    if fuzzy_syllable_match(&forms.syllables, query_lower) {
        return Some(35);
    }

    if let Some(dept) = department
        && dept.to_lowercase().contains(query_lower)
    {
        return Some(25);
    }

    None
}

fn fuzzy_syllable_match(syllables: &[String], query: &str) -> bool {
    fn dfs(syllables: &[String], idx: usize, rem: &str) -> bool {
        if rem.is_empty() {
            return true;
        }
        if idx >= syllables.len() {
            return false;
        }
        // Option 1: skip this syllable
        if dfs(syllables, idx + 1, rem) {
            return true;
        }
        // Option 2: consume a non-empty prefix of syllables[idx]
        let syl = &syllables[idx];
        let max_len = syl.len().min(rem.len());
        for take in (1..=max_len).rev() {
            if syl.is_char_boundary(take)
                && rem.is_char_boundary(take)
                && &syl[..take] == &rem[..take]
                && dfs(syllables, idx + 1, &rem[take..])
            {
                return true;
            }
        }
        false
    }
    dfs(syllables, 0, query)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn matches_chinese_pinyin_initials_and_fuzzy() {
        assert!(match_score("lxm", "李小明", None, None, None).unwrap() >= 80);
        assert!(match_score("lixiaoming", "李小明", None, None, None).unwrap() >= 70);
        assert!(match_score("lixiao", "李小明", None, None, None).unwrap() >= 70);
        assert!(match_score("lx", "李小明", None, None, None).unwrap() >= 80);
        assert!(match_score("lxiaom", "李小明", None, None, None).unwrap() >= 35);
        assert!(match_score("xmdj", "项目对接群", None, None, None).unwrap() >= 80);
        assert!(match_score("alice", "张三", Some("Alice Zhang"), None, None).unwrap() >= 90);
        assert!(match_score("zzzz", "李小明", None, None, None).is_none());
    }
}
