#!/usr/bin/env python3
"""
Build offline SQLite vocabulary database (assets/db/vocab.db) for Flutter.

Data sources (auto-detected in raw_data/ or scripts/raw_data/):
- ecdict.csv: Base English-Chinese dictionary (phonetics, translations, POS,
  Collins/Oxford ratings, BNC/FRQ frequency, inflections, exam tags).
- CET4luan_2.json / CET6_2.json: Curated CET-4 / CET-6 wordbooks with rich
  example sentences, phrases, synonyms, related words, and US/UK phonetics.
- *PEPXiaoXue*.zip: PEP Primary School English wordbooks (Grades 3-6).
"""

from __future__ import annotations

import csv
import datetime
import glob
import json
import os
import random
import re
import sqlite3
import sys
import time
import zipfile
from pathlib import Path
from typing import Any

import pyphen
from rapidfuzz.distance import Levenshtein

# Project root is parent of scripts/
SCRIPT_DIR = Path(__file__).resolve().parent
PROJECT_ROOT = SCRIPT_DIR.parent
OUTPUT_DB = PROJECT_ROOT / "assets" / "db" / "vocab.db"

# Candidate locations for raw_data
RAW_DATA_CANDIDATES = [
    PROJECT_ROOT / "raw_data",
    SCRIPT_DIR / "raw_data",
]

# Exam tag books derived from ECDICT (in addition to JSON wordbooks)
ECDICT_TAG_BOOKS = [
    ("zk", "中考核心词汇", "middle", "初中英语中考高频与核心词汇", 20),
    ("gk", "高考核心词汇", "high", "高中英语高考大纲核心词汇", 30),
    ("ky", "考研核心词汇", "grad", "全国硕士研究生入学考试英语词汇", 60),
    ("toefl", "TOEFL 托福词汇", "abroad", "托福考试核心词汇", 70),
    ("ielts", "IELTS 雅思词汇", "abroad", "雅思考试核心词汇", 80),
    ("gre", "GRE 核心词汇", "abroad", "GRE 考试高阶词汇", 90),
]

PEP_BOOK_META = {
    "PEPXiaoXue3_1": ("pep_3_1", "人教版小学英语三年级上册", 1),
    "PEPXiaoXue3_2": ("pep_3_2", "人教版小学英语三年级下册", 2),
    "PEPXiaoXue4_1": ("pep_4_1", "人教版小学英语四年级上册", 3),
    "PEPXiaoXue4_2": ("pep_4_2", "人教版小学英语四年级下册", 4),
    "PEPXiaoXue5_1": ("pep_5_1", "人教版小学英语五年级上册", 5),
    "PEPXiaoXue5_2": ("pep_5_2", "人教版小学英语五年级下册", 6),
    "PEPXiaoXue6_1": ("pep_6_1", "人教版小学英语六年级上册", 7),
    "PEPXiaoXue6_2": ("pep_6_2", "人教版小学英语六年级下册", 8),
}

# Ultra-basic stopwords excluded from cet46_core (preserving common CET-4/6 polysemous words
# such as march/mine/miss/will/can/second/spring/present/novel/well/fine/fair/kind/mean)
BASIC_STOPWORDS: set[str] = {
    # Articles, be-verbs, basic auxiliaries & greetings
    "a", "an", "the",
    "am", "is", "are", "was", "were", "be", "been", "being",
    "do", "does", "did", "done",
    "have", "has", "had",
    "not", "no", "yes", "ok", "okay", "hi", "hello", "hey", "bye", "goodbye",
    "please", "thank", "thanks", "sorry",
    # Basic pronouns
    "i", "me", "my", "myself",
    "you", "your", "yours", "yourself", "yourselves",
    "he", "him", "his", "himself",
    "she", "her", "hers", "herself",
    "it", "its", "itself",
    "we", "us", "our", "ours", "ourselves",
    "they", "them", "their", "theirs", "themselves",
    "this", "that", "these", "those",
    "who", "whom", "whose", "which", "what",
    "someone", "somebody", "something",
    "anyone", "anybody", "anything",
    "everyone", "everybody", "everything",
    "nobody", "nothing",
    # Basic conjunctions, prepositions & adverbs
    "and", "or", "but", "if", "of", "to", "in", "on", "at", "from",
    "into", "onto", "with", "because", "than", "then",
    "here", "there", "where", "when", "why", "how",
    "very", "too", "also", "now", "today", "tomorrow", "yesterday",
    # Cardinal numbers
    "zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten",
    "eleven", "twelve", "thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen",
    "twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety",
    "hundred", "thousand", "million",
    # Days of the week
    "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday",
    # Months of the year (keep 'march' for CET meaning 行军/游行/进军)
    "january", "february", "april", "may", "june", "july", "august",
    "september", "october", "november", "december",
    # Basic family & titles
    "father", "mother", "dad", "daddy", "mom", "mommy", "mum", "mummy",
    "brother", "sister", "son", "daughter",
    "grandfather", "grandmother", "grandpa", "grandma",
    "uncle", "aunt", "cousin", "husband", "wife",
    "boy", "girl", "man", "woman", "child", "children", "baby", "kid",
    "mr", "mrs", "ms",
}

EXCHANGE_FORM_KEYS = {"p", "d", "i", "3", "r", "t", "s", "0"}
CONSONANTS = set("bcdfghjklmnpqrstvwxz")
VOWELS = set("aeiou")


def get_first_line_translation(rec: dict[str, Any]) -> str:
    trans = rec.get("translation") or ""
    if trans:
        first = trans.split("\n", 1)[0].strip()
        if first:
            return first
    defn = rec.get("definition") or ""
    if defn:
        return defn.split("\n", 1)[0].strip()
    return ""


def parse_exchange(word_lower: str, exchange: str) -> tuple[set[str], set[str]]:
    """Return (all_exchange_forms, base_lemmas) for inflection exclusion."""
    forms: set[str] = {word_lower}
    lemmas: set[str] = {word_lower}
    if not exchange:
        return forms, lemmas
    for part in exchange.split("/"):
        if ":" not in part:
            continue
        k, v = part.split(":", 1)
        k = k.strip()
        v = v.strip().lower()
        if not v or k not in EXCHANGE_FORM_KEYS:
            continue
        forms.add(v)
        if k == "0":
            lemmas.add(v)
    return forms, lemmas


def build_rule_inflections(w: str) -> set[str]:
    """Generate common English inflectional variants of word_lower."""
    variants: set[str] = set()
    n = len(w)
    if n < 3 or not w.isalpha():
        return variants

    variants.add(w + "s")
    if w.endswith(("s", "x", "z", "o")) or w.endswith(("ch", "sh")):
        variants.add(w + "es")

    if w.endswith("e"):
        variants.add(w + "d")
        variants.add(w + "r")
        variants.add(w + "st")
        if w.endswith("ie"):
            variants.add(w[:-2] + "ying")
        elif not w.endswith("ee"):
            variants.add(w[:-1] + "ing")
    else:
        variants.add(w + "ed")
        variants.add(w + "ing")
        variants.add(w + "er")
        variants.add(w + "est")

    if w.endswith("y") and w[-2] not in VOWELS:
        stem = w[:-1]
        variants.add(stem + "ies")
        variants.add(stem + "ied")
        variants.add(stem + "ier")
        variants.add(stem + "iest")

    if w.endswith("f"):
        variants.add(w[:-1] + "ves")
    elif w.endswith("fe") and n >= 4:
        variants.add(w[:-2] + "ves")

    if w[-1] in CONSONANTS and w[-2] in VOWELS:
        dbl = w + w[-1]
        variants.add(dbl + "ed")
        variants.add(dbl + "ing")
        variants.add(dbl + "er")
        variants.add(dbl + "est")

    return variants


def is_simple_inflection(
    w1: str,
    w2: str,
    ex_forms: dict[str, set[str]],
    base_lemmas: dict[str, set[str]],
    rule_forms: dict[str, set[str]],
) -> bool:
    if w1 == w2:
        return True
    if w2 in ex_forms[w1] or w1 in ex_forms[w2]:
        return True
    if base_lemmas[w1] & base_lemmas[w2]:
        return True
    if w2 in rule_forms[w1] or w1 in rule_forms[w2]:
        return True
    return False


def generate_cet46_distractors(
    cet46_words: list[str], words_map: dict[str, dict[str, Any]]
) -> None:
    """Compute top-3 orthographically similar distractors within cet46_core."""
    first_trans: dict[str, str] = {}
    ex_forms: dict[str, set[str]] = {}
    base_lemmas: dict[str, set[str]] = {}
    rule_forms: dict[str, set[str]] = {}
    by_len: dict[int, list[str]] = {}

    for wl in cet46_words:
        rec = words_map[wl]
        ft = get_first_line_translation(rec)
        first_trans[wl] = ft
        ef, bl = parse_exchange(wl, rec["exchange"])
        ex_forms[wl] = ef
        base_lemmas[wl] = bl
        rule_forms[wl] = build_rule_inflections(wl)
        if ft:
            by_len.setdefault(len(wl), []).append(wl)

    lev_distance = Levenshtein.distance

    for wl in cet46_words:
        w_len = len(wl)
        top: list[tuple[int, int, str]] = []
        cutoff: int | None = None

        for delta in (0, -1, 1, -2, 2):
            len_diff = abs(delta)
            if cutoff is not None and len_diff > cutoff:
                continue
            candidates = by_len.get(w_len + delta)
            if not candidates:
                continue
            for cand in candidates:
                if cand == wl:
                    continue
                if cutoff is None:
                    d = lev_distance(wl, cand)
                else:
                    d = lev_distance(wl, cand, score_cutoff=cutoff)
                    if d > cutoff:
                        continue
                key = (d, len_diff, cand)
                if len(top) == 3 and key >= top[2]:
                    continue
                if is_simple_inflection(wl, cand, ex_forms, base_lemmas, rule_forms):
                    continue
                top.append(key)
                top.sort()
                if len(top) > 3:
                    top.pop()
                if len(top) == 3:
                    cutoff = top[2][0]

        distractors = [
            {
                "word": words_map[cand]["word"],
                "translation": first_trans[cand],
            }
            for _, _, cand in top
        ]
        words_map[wl]["distractors_json"] = json.dumps(
            distractors, ensure_ascii=False, separators=(",", ":")
        )


def find_raw_data_dir() -> Path:
    for candidate in RAW_DATA_CANDIDATES:
        if candidate.is_dir() and (candidate / "ecdict.csv").exists():
            return candidate
    raise FileNotFoundError(
        "Could not find ecdict.csv in any of: "
        + ", ".join(str(p) for p in RAW_DATA_CANDIDATES)
    )


def clean_text(text: str | None) -> str:
    if not text:
        return ""
    # ECDICT stores literal "\n" sequences inside CSV fields
    s = text.replace("\\r\\n", "\n").replace("\\n", "\n").replace("\r\n", "\n")
    lines = [line.strip() for line in s.split("\n")]
    lines = [line for line in lines if line]
    return "\n".join(lines).strip()


def clean_phonetic(text: str | None) -> str:
    if not text:
        return ""
    s = text.strip().strip("/[]").strip()
    return s


def parse_int(val: Any, default: int = 0) -> int:
    if val is None:
        return default
    s = str(val).strip()
    if not s:
        return default
    try:
        return int(float(s))
    except ValueError:
        return default


def is_valid_headword(word: str) -> bool:
    if not word:
        return False
    # Filter out overly long strings or non-ASCII-letter junk
    if len(word) > 64:
        return False
    return bool(re.search(r"[A-Za-z]", word))


def parse_youdao_entry(obj: dict[str, Any]) -> dict[str, Any] | None:
    head_word = (obj.get("headWord") or "").strip()
    if not is_valid_headword(head_word):
        return None

    word_rank = parse_int(obj.get("wordRank"), 0)
    w_content = (
        obj.get("content", {})
        .get("word", {})
        .get("content", {})
    )
    if not isinstance(w_content, dict):
        w_content = {}

    usphone = clean_phonetic(w_content.get("usphone"))
    ukphone = clean_phonetic(w_content.get("ukphone"))
    fallback_phone = clean_phonetic(w_content.get("phone"))
    if not usphone and fallback_phone:
        usphone = fallback_phone
    if not ukphone and fallback_phone:
        ukphone = fallback_phone

    # Translations
    trans_list = w_content.get("trans") or []
    cn_lines: list[str] = []
    en_lines: list[str] = []
    pos_set: list[str] = []
    for item in trans_list:
        if not isinstance(item, dict):
            continue
        pos = (item.get("pos") or "").strip()
        tran_cn = (item.get("tranCn") or "").strip()
        tran_other = (item.get("tranOther") or "").strip()
        if pos and pos not in pos_set:
            pos_set.append(pos)
        if tran_cn:
            prefix = f"{pos}. " if pos and not pos.endswith(".") else (f"{pos} " if pos else "")
            cn_lines.append(f"{prefix}{tran_cn}")
        if tran_other:
            prefix = f"{pos}. " if pos and not pos.endswith(".") else (f"{pos} " if pos else "")
            en_lines.append(f"{prefix}{tran_other}")

    # Example sentences (regular + realExamSentence)
    sentences: list[dict[str, str]] = []
    seen_sent: set[str] = set()
    for s_item in (w_content.get("sentence") or {}).get("sentences") or []:
        en = (s_item.get("sContent") or "").strip()
        cn = (s_item.get("sCn") or "").strip()
        if en and en.lower() not in seen_sent:
            seen_sent.add(en.lower())
            sentences.append({"en": en, "cn": cn})
        if len(sentences) >= 5:
            break

    if len(sentences) < 5:
        for s_item in (w_content.get("realExamSentence") or {}).get("sentences") or []:
            en = (s_item.get("sContent") or "").strip()
            src = s_item.get("sourceInfo") or {}
            src_label = " ".join(
                str(src.get(k, "")).strip()
                for k in ("year", "level", "paper", "type")
                if src.get(k)
            )
            if en and en.lower() not in seen_sent:
                seen_sent.add(en.lower())
                entry = {"en": en, "cn": ""}
                if src_label:
                    entry["source"] = src_label
                sentences.append(entry)
            if len(sentences) >= 5:
                break

    # Phrases
    phrases: list[dict[str, str]] = []
    seen_phrases: set[str] = set()
    for p_item in (w_content.get("phrase") or {}).get("phrases") or []:
        en = (p_item.get("pContent") or "").strip()
        cn = (p_item.get("pCn") or "").strip()
        if en and en.lower() not in seen_phrases:
            seen_phrases.add(en.lower())
            phrases.append({"en": en, "cn": cn})
        if len(phrases) >= 8:
            break

    # Synonyms
    synonyms: list[dict[str, Any]] = []
    for sy_item in (w_content.get("syno") or {}).get("synos") or []:
        pos = (sy_item.get("pos") or "").strip()
        tran = (sy_item.get("tran") or "").strip()
        hwds = [
            (h.get("w") or "").strip()
            for h in (sy_item.get("hwds") or [])
            if (h.get("w") or "").strip()
        ]
        if hwds:
            synonyms.append({"pos": pos, "tran": tran, "words": hwds[:6]})
        if len(synonyms) >= 5:
            break

    # Related words
    rel_words: list[dict[str, Any]] = []
    for rel_item in (w_content.get("relWord") or {}).get("rels") or []:
        pos = (rel_item.get("pos") or "").strip()
        words_sub = []
        for rw in rel_item.get("words") or []:
            hwd = (rw.get("hwd") or "").strip()
            tran = (rw.get("tran") or "").strip()
            if hwd:
                words_sub.append({"word": hwd, "tran": tran})
        if words_sub:
            rel_words.append({"pos": pos, "words": words_sub[:6]})
        if len(rel_words) >= 5:
            break

    # Memory method
    rem_method = ((w_content.get("remMethod") or {}).get("val") or "").strip()

    return {
        "word": head_word,
        "word_lower": head_word.lower(),
        "word_rank": word_rank,
        "phonetic_uk": ukphone,
        "phonetic_us": usphone,
        "translation": "\n".join(cn_lines),
        "definition": "\n".join(en_lines),
        "pos": "/".join(pos_set),
        "sentences": sentences,
        "phrases": phrases,
        "synonyms": synonyms,
        "rel_words": rel_words,
        "rem_method": rem_method,
    }


def load_jsonl_lines(lines_iter) -> list[dict[str, Any]]:
    entries: list[dict[str, Any]] = []
    for raw_line in lines_iter:
        if isinstance(raw_line, bytes):
            line = raw_line.decode("utf-8", errors="replace").strip()
        else:
            line = raw_line.strip()
        if not line:
            continue
        try:
            obj = json.loads(line)
        except json.JSONDecodeError:
            continue
        parsed = parse_youdao_entry(obj)
        if parsed:
            entries.append(parsed)
    return entries


def merge_json_word_data(existing: dict[str, Any], incoming: dict[str, Any]) -> None:
    """Merge rich JSON fields into existing word record (prefer non-empty, union lists)."""
    if not existing["phonetic_uk"] and incoming["phonetic_uk"]:
        existing["phonetic_uk"] = incoming["phonetic_uk"]
    if not existing["phonetic_us"] and incoming["phonetic_us"]:
        existing["phonetic_us"] = incoming["phonetic_us"]
    if not existing["translation"] and incoming["translation"]:
        existing["translation"] = incoming["translation"]
    if not existing["definition"] and incoming["definition"]:
        existing["definition"] = incoming["definition"]
    if not existing["pos"] and incoming["pos"]:
        existing["pos"] = incoming["pos"]
    if not existing["rem_method"] and incoming["rem_method"]:
        existing["rem_method"] = incoming["rem_method"]

    # Merge sentences up to 5
    if len(existing["sentences"]) < 5 and incoming["sentences"]:
        seen = {s["en"].lower() for s in existing["sentences"]}
        for s in incoming["sentences"]:
            if s["en"].lower() not in seen:
                existing["sentences"].append(s)
                seen.add(s["en"].lower())
            if len(existing["sentences"]) >= 5:
                break

    # Merge phrases up to 8
    if len(existing["phrases"]) < 8 and incoming["phrases"]:
        seen = {p["en"].lower() for p in existing["phrases"]}
        for p in incoming["phrases"]:
            if p["en"].lower() not in seen:
                existing["phrases"].append(p)
                seen.add(p["en"].lower())
            if len(existing["phrases"]) >= 8:
                break

    if not existing["synonyms"] and incoming["synonyms"]:
        existing["synonyms"] = incoming["synonyms"]
    if not existing["rel_words"] and incoming["rel_words"]:
        existing["rel_words"] = incoming["rel_words"]


def create_schema(conn: sqlite3.Connection) -> None:
    conn.executescript(
        """
        PRAGMA journal_mode = OFF;
        PRAGMA synchronous = OFF;
        PRAGMA temp_store = MEMORY;
        PRAGMA foreign_keys = ON;

        CREATE TABLE metadata (
            key TEXT PRIMARY KEY,
            value TEXT NOT NULL
        );

        CREATE TABLE words (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            word TEXT NOT NULL,
            word_lower TEXT NOT NULL UNIQUE,
            phonetic_uk TEXT NOT NULL DEFAULT '',
            phonetic_us TEXT NOT NULL DEFAULT '',
            translation TEXT NOT NULL DEFAULT '',
            definition TEXT NOT NULL DEFAULT '',
            pos TEXT NOT NULL DEFAULT '',
            collins INTEGER NOT NULL DEFAULT 0,
            oxford INTEGER NOT NULL DEFAULT 0,
            tags TEXT NOT NULL DEFAULT '',
            bnc INTEGER NOT NULL DEFAULT 0,
            frq INTEGER NOT NULL DEFAULT 0,
            exchange TEXT NOT NULL DEFAULT '',
            sentences_json TEXT NOT NULL DEFAULT '[]',
            phrases_json TEXT NOT NULL DEFAULT '[]',
            synonyms_json TEXT NOT NULL DEFAULT '[]',
            rel_words_json TEXT NOT NULL DEFAULT '[]',
            rem_method TEXT NOT NULL DEFAULT '',
            syllable_word TEXT NOT NULL DEFAULT '',
            distractors_json TEXT NOT NULL DEFAULT '[]'
        );

        CREATE TABLE books (
            id TEXT PRIMARY KEY,
            name TEXT NOT NULL,
            category TEXT NOT NULL,
            description TEXT NOT NULL DEFAULT '',
            word_count INTEGER NOT NULL DEFAULT 0,
            sort_order INTEGER NOT NULL DEFAULT 0
        );

        CREATE TABLE book_words (
            book_id TEXT NOT NULL,
            word_id INTEGER NOT NULL,
            word_rank INTEGER NOT NULL DEFAULT 0,
            PRIMARY KEY (book_id, word_id),
            FOREIGN KEY (book_id) REFERENCES books(id) ON DELETE CASCADE,
            FOREIGN KEY (word_id) REFERENCES words(id) ON DELETE CASCADE
        );
        """
    )


def create_indexes(conn: sqlite3.Connection) -> None:
    conn.executescript(
        """
        CREATE INDEX idx_words_word ON words(word);
        CREATE INDEX idx_words_collins ON words(collins);
        CREATE INDEX idx_words_oxford ON words(oxford);
        CREATE INDEX idx_words_frq ON words(frq);
        CREATE INDEX idx_book_words_book_rank ON book_words(book_id, word_rank);
        CREATE INDEX idx_book_words_word ON book_words(word_id);
        """
    )


def build_database() -> None:
    start_time = time.perf_counter()
    raw_dir = find_raw_data_dir()
    print(f"[INFO] Using raw_data directory: {raw_dir}")

    # Store curated wordbooks: book_id -> (meta_tuple, list[(word_lower, rank)])
    books_meta: dict[str, tuple[str, str, str, int]] = {}
    book_word_lists: dict[str, list[tuple[str, int]]] = {}

    # Rich word records keyed by word_lower
    words_map: dict[str, dict[str, Any]] = {}

    def ensure_word_record(parsed: dict[str, Any], extra_tag: str | None = None) -> None:
        wl = parsed["word_lower"]
        if wl not in words_map:
            words_map[wl] = {
                "word": parsed["word"],
                "word_lower": wl,
                "phonetic_uk": parsed["phonetic_uk"],
                "phonetic_us": parsed["phonetic_us"],
                "translation": parsed["translation"],
                "definition": parsed["definition"],
                "pos": parsed["pos"],
                "collins": 0,
                "oxford": 0,
                "tags": set(),
                "bnc": 0,
                "frq": 0,
                "exchange": "",
                "sentences": list(parsed["sentences"]),
                "phrases": list(parsed["phrases"]),
                "synonyms": list(parsed["synonyms"]),
                "rel_words": list(parsed["rel_words"]),
                "rem_method": parsed["rem_method"],
                "syllable_word": "",
                "distractors_json": "[]",
            }
        else:
            merge_json_word_data(words_map[wl], parsed)
        if extra_tag:
            words_map[wl]["tags"].add(extra_tag)

    # 1. Load CET-4 JSON
    cet4_path = raw_dir / "CET4luan_2.json"
    if cet4_path.exists():
        print(f"[INFO] Loading {cet4_path.name}...")
        with cet4_path.open("r", encoding="utf-8") as f:
            entries = load_jsonl_lines(f)
        books_meta["cet4"] = (
            "大学英语四级核心词汇",
            "college",
            "大学英语四级 (CET-4) 乱序版核心词汇，含例句、短语与同近义词",
            40,
        )
        book_word_lists["cet4"] = []
        seen_in_book: set[str] = set()
        for idx, e in enumerate(entries, start=1):
            ensure_word_record(e, extra_tag="cet4")
            wl = e["word_lower"]
            if wl not in seen_in_book:
                seen_in_book.add(wl)
                book_word_lists["cet4"].append((wl, e["word_rank"] or idx))
        print(f"       Loaded {len(book_word_lists['cet4'])} CET-4 words.")

    # 2. Load CET-6 JSON
    cet6_path = raw_dir / "CET6_2.json"
    if cet6_path.exists():
        print(f"[INFO] Loading {cet6_path.name}...")
        with cet6_path.open("r", encoding="utf-8") as f:
            entries = load_jsonl_lines(f)
        books_meta["cet6"] = (
            "大学英语六级核心词汇",
            "college",
            "大学英语六级 (CET-6) 核心词汇，含真题例句、短语与同根词",
            50,
        )
        book_word_lists["cet6"] = []
        seen_in_book = set()
        for idx, e in enumerate(entries, start=1):
            ensure_word_record(e, extra_tag="cet6")
            wl = e["word_lower"]
            if wl not in seen_in_book:
                seen_in_book.add(wl)
                book_word_lists["cet6"].append((wl, e["word_rank"] or idx))
        print(f"       Loaded {len(book_word_lists['cet6'])} CET-6 words.")

    # 3. Load PEP Primary School ZIPs (if present)
    pep_zips = sorted(glob.glob(str(raw_dir / "*PEPXiaoXue*.zip")))
    if pep_zips:
        print(f"[INFO] Loading {len(pep_zips)} PEP Primary School zip files...")
        for zp in pep_zips:
            with zipfile.ZipFile(zp, "r") as zf:
                for member in zf.namelist():
                    if not member.endswith(".json"):
                        continue
                    stem = Path(member).stem
                    book_id, book_name, sort_order = PEP_BOOK_META.get(
                        stem, (stem.lower(), stem, 10)
                    )
                    with zf.open(member, "r") as mf:
                        entries = load_jsonl_lines(mf)
                    books_meta[book_id] = (
                        book_name,
                        "primary",
                        f"{book_name}同步词汇表",
                        sort_order,
                    )
                    book_word_lists[book_id] = []
                    seen_in_book = set()
                    for idx, e in enumerate(entries, start=1):
                        ensure_word_record(e, extra_tag="pep")
                        wl = e["word_lower"]
                        if wl not in seen_in_book:
                            seen_in_book.add(wl)
                            book_word_lists[book_id].append((wl, e["word_rank"] or idx))
        print(f"       Loaded {len(pep_zips)} PEP wordbooks.")

    # 4. Stream ecdict.csv: enrich existing JSON words + include core tagged/Collins/Oxford words
    ecdict_path = raw_dir / "ecdict.csv"
    print(f"[INFO] Streaming and cleaning {ecdict_path.name}...")

    tag_book_words: dict[str, list[tuple[str, int]]] = {
        bid: [] for bid, _, _, _, _ in ECDICT_TAG_BOOKS
    }
    tag_book_seen: dict[str, set[str]] = {
        bid: set() for bid, _, _, _, _ in ECDICT_TAG_BOOKS
    }

    ecdict_total = 0
    ecdict_kept = 0
    ecdict_enriched = 0

    with ecdict_path.open("r", encoding="utf-8-sig", newline="") as f:
        reader = csv.DictReader(f)
        for row in reader:
            ecdict_total += 1
            word = (row.get("word") or "").strip()
            if not is_valid_headword(word):
                continue
            wl = word.lower()

            raw_tags = [t.strip().lower() for t in (row.get("tag") or "").split() if t.strip()]
            collins = parse_int(row.get("collins"), 0)
            oxford = parse_int(row.get("oxford"), 0)
            bnc = parse_int(row.get("bnc"), 0)
            frq = parse_int(row.get("frq"), 0)
            in_json_books = wl in words_map

            # Keep if: in our JSON wordbooks, OR has exam tags, OR Oxford 3000, OR Collins >= 1
            if not (in_json_books or raw_tags or oxford > 0 or collins > 0):
                continue

            translation = clean_text(row.get("translation"))
            definition = clean_text(row.get("definition"))
            phonetic = clean_phonetic(row.get("phonetic"))
            pos = (row.get("pos") or "").strip()
            exchange = (row.get("exchange") or "").strip()

            # Skip entries with neither Chinese translation nor English definition
            if not in_json_books and not translation and not definition:
                continue

            if in_json_books:
                rec = words_map[wl]
                ecdict_enriched += 1
                # Prefer ECDICT for complete metadata (Collins, Oxford, frequency, exchange)
                rec["collins"] = max(rec["collins"], collins)
                rec["oxford"] = max(rec["oxford"], oxford)
                if bnc > 0 and (rec["bnc"] == 0 or bnc < rec["bnc"]):
                    rec["bnc"] = bnc
                if frq > 0 and (rec["frq"] == 0 or frq < rec["frq"]):
                    rec["frq"] = frq
                if exchange and not rec["exchange"]:
                    rec["exchange"] = exchange
                if pos and not rec["pos"]:
                    rec["pos"] = pos
                # Fill phonetics if missing from JSON
                if phonetic:
                    if not rec["phonetic_uk"]:
                        rec["phonetic_uk"] = phonetic
                    if not rec["phonetic_us"]:
                        rec["phonetic_us"] = phonetic
                # ECDICT translations are often more comprehensive when JSON only has 1 brief gloss;
                # keep JSON translation if present, or fallback to ECDICT
                if not rec["translation"] and translation:
                    rec["translation"] = translation
                if not rec["definition"] and definition:
                    rec["definition"] = definition
                for t in raw_tags:
                    rec["tags"].add(t)
            else:
                ecdict_kept += 1
                words_map[wl] = {
                    "word": word,
                    "word_lower": wl,
                    "phonetic_uk": phonetic,
                    "phonetic_us": phonetic,
                    "translation": translation,
                    "definition": definition,
                    "pos": pos,
                    "collins": collins,
                    "oxford": oxford,
                    "tags": set(raw_tags),
                    "bnc": bnc,
                    "frq": frq,
                    "exchange": exchange,
                    "sentences": [],
                    "phrases": [],
                    "synonyms": [],
                    "rel_words": [],
                    "rem_method": "",
                    "syllable_word": "",
                    "distractors_json": "[]",
                }

            # Register into ECDICT tag-based books (zk, gk, ky, toefl, ielts, gre)
            for bid, _, _, _, _ in ECDICT_TAG_BOOKS:
                if bid in raw_tags and wl not in tag_book_seen[bid]:
                    tag_book_seen[bid].add(wl)
                    # Sort rank will be assigned by frequency later
                    tag_book_words[bid].append((wl, frq if frq > 0 else 999999))

    print(
        f"       Scanned {ecdict_total:,} ECDICT rows -> "
        f"enriched {ecdict_enriched:,} book words, added {ecdict_kept:,} core words."
    )

    # Register ECDICT tag-based books
    for bid, name, category, desc, sort_order in ECDICT_TAG_BOOKS:
        if tag_book_words[bid]:
            # Sort by corpus frequency ascending (most common first), then alphabetically
            sorted_list = sorted(tag_book_words[bid], key=lambda x: (x[1], x[0]))
            books_meta[bid] = (name, category, desc, sort_order)
            book_word_lists[bid] = [
                (wl, rank) for rank, (wl, _) in enumerate(sorted_list, start=1)
            ]

    # 4.5 Build cet46_core (merge cet4 + cet6, dedup keeping cet4 order first,
    #     exclude all PEP primary school words and basic stopwords)
    pep_book_ids = {bid for bid, _, _ in PEP_BOOK_META.values()}
    pep_words: set[str] = set()
    for pbid in pep_book_ids:
        for wl, _ in book_word_lists.get(pbid, []):
            pep_words.add(wl)

    cet4_ordered = sorted(book_word_lists.get("cet4", []), key=lambda x: x[1])
    cet6_ordered = sorted(book_word_lists.get("cet6", []), key=lambda x: x[1])
    cet46_core_words: list[str] = []
    seen_core: set[str] = set()
    for wl, _ in cet4_ordered + cet6_ordered:
        if wl in seen_core or wl in pep_words or wl in BASIC_STOPWORDS:
            continue
        if wl not in words_map:
            continue
        seen_core.add(wl)
        cet46_core_words.append(wl)

    books_meta["cet46_core"] = (
        "大学英语四六级核心词汇",
        "college",
        "合并四级与六级词汇，去重并剔除小学词汇及基础停用词的核心背词书",
        35,
    )
    book_word_lists["cet46_core"] = [
        (wl, rank) for rank, wl in enumerate(cet46_core_words, start=1)
    ]
    print(f"[INFO] Built cet46_core wordbook: {len(cet46_core_words):,} words.")

    # 4.6 Generate syllable_word for all words in words_map
    print(f"[INFO] Generating syllable_word for {len(words_map):,} words...")
    hyphenator = pyphen.Pyphen(lang="en_US")
    for rec in words_map.values():
        rec["syllable_word"] = hyphenator.inserted(rec["word"], "·")

    # 4.7 Generate distractors_json for cet46_core words
    print(f"[INFO] Generating distractors_json for {len(cet46_core_words):,} cet46_core words...")
    generate_cet46_distractors(cet46_core_words, words_map)

    # 5. Write SQLite database
    OUTPUT_DB.parent.mkdir(parents=True, exist_ok=True)
    if OUTPUT_DB.exists():
        OUTPUT_DB.unlink()

    print(f"[INFO] Writing SQLite database to {OUTPUT_DB}...")
    conn = sqlite3.connect(str(OUTPUT_DB))
    try:
        create_schema(conn)

        # Insert words in deterministic alphabetical order
        sorted_words = sorted(words_map.values(), key=lambda x: x["word_lower"])
        word_id_map: dict[str, int] = {}

        cur = conn.cursor()
        for rec in sorted_words:
            tags_str = " ".join(sorted(rec["tags"]))
            cur.execute(
                """
                INSERT INTO words (
                    word, word_lower, phonetic_uk, phonetic_us,
                    translation, definition, pos,
                    collins, oxford, tags, bnc, frq, exchange,
                    sentences_json, phrases_json, synonyms_json,
                    rel_words_json, rem_method,
                    syllable_word, distractors_json
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                (
                    rec["word"],
                    rec["word_lower"],
                    rec["phonetic_uk"],
                    rec["phonetic_us"],
                    rec["translation"],
                    rec["definition"],
                    rec["pos"],
                    rec["collins"],
                    rec["oxford"],
                    tags_str,
                    rec["bnc"],
                    rec["frq"],
                    rec["exchange"],
                    json.dumps(rec["sentences"], ensure_ascii=False, separators=(",", ":")),
                    json.dumps(rec["phrases"], ensure_ascii=False, separators=(",", ":")),
                    json.dumps(rec["synonyms"], ensure_ascii=False, separators=(",", ":")),
                    json.dumps(rec["rel_words"], ensure_ascii=False, separators=(",", ":")),
                    rec["rem_method"],
                    rec["syllable_word"],
                    rec["distractors_json"],
                ),
            )
            word_id_map[rec["word_lower"]] = cur.lastrowid

        # Insert books and book_words
        for bid, (name, category, desc, sort_order) in sorted(
            books_meta.items(), key=lambda kv: kv[1][3]
        ):
            entries = book_word_lists.get(bid, [])
            cur.execute(
                """
                INSERT INTO books (id, name, category, description, word_count, sort_order)
                VALUES (?, ?, ?, ?, ?, ?)
                """,
                (bid, name, category, desc, len(entries), sort_order),
            )
            cur.executemany(
                """
                INSERT OR IGNORE INTO book_words (book_id, word_id, word_rank)
                VALUES (?, ?, ?)
                """,
                [(bid, word_id_map[wl], rank) for wl, rank in entries if wl in word_id_map],
            )

        # Insert metadata
        now_iso = datetime.datetime.now(datetime.timezone.utc).isoformat()
        meta_rows = [
            ("schema_version", "2"),
            ("built_at", now_iso),
            ("total_words", str(len(sorted_words))),
            ("total_books", str(len(books_meta))),
            ("sources", "ECDICT, CET4luan_2, CET6_2, PEPXiaoXue"),
        ]
        cur.executemany("INSERT INTO metadata (key, value) VALUES (?, ?)", meta_rows)

        create_indexes(conn)
        conn.commit()

        print("[INFO] Running ANALYZE and VACUUM...")
        conn.execute("ANALYZE;")
        conn.execute("VACUUM;")
        conn.commit()
    finally:
        conn.close()

    elapsed = time.perf_counter() - start_time
    size_mb = OUTPUT_DB.stat().st_size / (1024 * 1024)
    print(
        f"[DONE] Built {OUTPUT_DB} ({size_mb:.2f} MB) with "
        f"{len(sorted_words):,} words and {len(books_meta)} books in {elapsed:.2f}s."
    )
    print(f"[SUMMARY] elapsed={elapsed:.2f}s | cet46_core={len(cet46_core_words)} | size={size_mb:.2f} MB")
    if cet46_core_words:
        samples = random.sample(cet46_core_words, min(3, len(cet46_core_words)))
        print("[SAMPLES]")
        for wl in samples:
            rec = words_map[wl]
            print(
                f"  word={rec['word']} | syllable_word={rec['syllable_word']} | "
                f"distractors_json={rec['distractors_json']}"
            )


if __name__ == "__main__":
    build_database()
