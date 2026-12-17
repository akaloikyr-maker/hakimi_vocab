#!/usr/bin/env python3
"""
Offline in-place enrichment for assets/db/vocab.db (v2 -> v3).
Strictly fill-empty-only: preserves all 19,509 rows and IDs, never overwrites
existing non-empty values.
"""

from __future__ import annotations

import csv
import heapq
import json
import os
import re
import shutil
import sqlite3
import sys
import tempfile
import time
from collections import defaultdict
from datetime import datetime, timezone
from pathlib import Path
from typing import Dict, List, Optional, Set, Tuple

from nltk.corpus import wordnet as wn
from rapidfuzz import fuzz, process

# ---------------------------------------------------------------------------
# Paths
# ---------------------------------------------------------------------------
ROOT_DIR = Path(__file__).resolve().parent.parent
DB_PATH = ROOT_DIR / "assets" / "db" / "vocab.db"
ECDICT_PATH = ROOT_DIR / "scripts" / "raw_data" / "ecdict.csv"

# ---------------------------------------------------------------------------
# Regex & Filters
# ---------------------------------------------------------------------------
RE_CJK = re.compile(r"[\u4e00-\u9fff]")
RE_ASCII_WORD = re.compile(r"^[a-z]+$")
RE_PHRASE = re.compile(r"^[a-z]{2,}(?: [a-z]+){1,2}$")
RE_PHRASE_CLEAN_TOKEN = re.compile(r"^[a-z]{2,}$")

# Strict domain / technical tag filter for everyday phrases
RE_BRACKET_TAG = re.compile(r"[\[\【][^\]\】]{1,12}[\]\】]")
RE_POS_PREFIX = re.compile(
    r"^(?:(?:n|v|vt|vi|adj|adv|prep|conj|pron|int|num|art|aux|phr|pl|abbr|a|ad)\.\s*)+",
    re.IGNORECASE,
)
PHRASE_BAD_KEYWORDS = (
    "[计]", "[医]", "[化]", "[经]", "[工]", "[电]", "[法]", "[生]",
    "[数]", "[物]", "[建]", "[农]", "[军]", "[天]", "[地]", "[机]",
    "[矿]", "[林]", "[航]", "[体]", "[音]", "[哲]", "[心]", "[宗]",
    "[史]", "[语]", "[文]", "[逻]", "[印]", "[纺]", "[冶]", "[核]",
    "[环]", "[财]", "[金]", "[商]", "[药]", "[解]", "[病]", "[植]",
    "[动]", "[昆]", "[微]", "[遗]", "[免]", "[神]", "[网络]",
    "人名", "地名", "姓氏", "男子名", "女子名", "缩写", "abbr.",
    "拉丁", "学名", "细菌", "病毒", "染色体", "化合物", "元素",
    "解剖", "病理", "药理", "晶体", "合金", "基因", "函数", "方程",
    "矩阵", "定理", "电路", "电压", "电流", "电阻", "电容", "晶体管",
)

STOPWORDS = {
    "a", "an", "the", "in", "on", "at", "to", "of", "for", "by", "with",
    "from", "as", "is", "are", "was", "were", "be", "been", "being", "or",
    "and", "not", "no", "it", "its", "he", "him", "his", "she", "her",
    "we", "us", "our", "they", "them", "their", "you", "your", "i", "me",
    "my", "this", "that", "these", "those", "one", "two", "all", "any",
    "some", "into", "onto", "upon", "out", "up", "down", "off", "over",
    "under", "about", "after", "before", "between", "through", "during",
    "without", "within", "against", "among", "if", "so", "but", "than",
    "then", "too", "very", "just", "can", "will", "would", "could", "should",
    "may", "might", "must", "do", "does", "did", "have", "has", "had",
}

WN_POS_MAP = {
    "n": "n",
    "v": "v",
    "a": "adj",
    "s": "adj",
    "r": "adv",
}

POS_ORDER = {"n": 0, "v": 1, "adj": 2, "adv": 3}

# ---------------------------------------------------------------------------
# High-frequency Latin / Greek Morpheme Tables (~140 entries)
# ---------------------------------------------------------------------------
# Prefixes: (prefix, meaning, high_precision_for_free_base)
PREFIXES: List[Tuple[str, str, bool]] = [
    ("counter", "反对/相反", True),
    ("contra", "反对/相反", True),
    ("pseudo", "伪/假", True),
    ("super", "超级/在…之上", True),
    ("inter", "在…之间/相互", True),
    ("intra", "在…内部", True),
    ("trans", "跨越/转变", True),
    ("ultra", "极端/超越", True),
    ("under", "在…之下/不足", True),
    ("multi", "多", True),
    ("micro", "微/小", True),
    ("macro", "宏/大", True),
    ("hyper", "过度/超", True),
    ("extra", "超出/额外", True),
    ("retro", "向后/追溯", True),
    ("over", "过度/在…之上", True),
    ("anti", "反/抗", True),
    ("auto", "自动/自身", True),
    ("fore", "预先/在前", True),
    ("hemi", "半", True),
    ("mini", "微型/小", True),
    ("mono", "单一", True),
    ("para", "旁边/类似", True),
    ("poly", "多", True),
    ("post", "在…之后", True),
    ("semi", "半", True),
    ("tele", "远程/电", True),
    ("vice", "副/代理", True),
    ("bio", "生命/生物", True),
    ("dis", "否定/分离", True),
    ("mid", "中间", True),
    ("mis", "错误/坏", True),
    ("neo", "新", True),
    ("non", "非/无", True),
    ("out", "超出/向外", True),
    ("pre", "预先/在前", True),
    ("pro", "向前/支持", False),
    ("sub", "在…下/次级", True),
    ("sym", "共同/相同", False),
    ("syn", "共同/相同", False),
    ("tri", "三", True),
    ("uni", "单一", True),
    ("com", "共同/加强", False),
    ("con", "共同/加强", False),
    ("col", "共同", False),
    ("cor", "共同", False),
    ("mal", "坏/不良", True),
    ("per", "贯穿/彻底", False),
    ("sur", "超过/在…上", False),
    ("un", "否定/相反", True),
    ("re", "再/回/重新", False),
    ("de", "向下/去除/否定", False),
    ("ex", "向外/前任", False),
    ("in", "向内/否定", False),
    ("im", "向内/否定", False),
    ("il", "否定", False),
    ("ir", "否定", False),
    ("en", "使…/进入", False),
    ("em", "使…/进入", False),
    ("co", "共同", False),
    ("bi", "双/两", False),
    ("ab", "离开/偏离", False),
    ("ad", "朝向/加强", False),
]
PREFIXES.sort(key=lambda x: -len(x[0]))

# High-frequency Latin/Greek roots (len >= 3 for high precision)
ROOTS: Dict[str, str] = {
    "act": "行动/做",
    "alt": "高",
    "anim": "生命/心神",
    "ann": "年",
    "enn": "年",
    "aqu": "水",
    "arch": "统治/主要",
    "astr": "星",
    "aud": "听",
    "audit": "听",
    "bio": "生命",
    "cap": "抓/拿/头",
    "capt": "抓/拿",
    "cept": "抓/拿",
    "ceed": "走/行",
    "cess": "走/行",
    "ced": "走/行",
    "cent": "百",
    "chron": "时间",
    "cid": "切/杀/落",
    "cis": "切/割",
    "claim": "呼喊/宣称",
    "clam": "呼喊",
    "clar": "清楚/明白",
    "clin": "倾斜",
    "clud": "关闭",
    "clus": "关闭",
    "cogn": "知道/认识",
    "cord": "心",
    "corp": "身体/团体",
    "cosm": "宇宙/秩序",
    "cred": "相信",
    "cult": "耕作/培养",
    "cur": "跑/关心",
    "curr": "跑/流",
    "curs": "跑",
    "cycl": "圆/环",
    "dem": "人民",
    "dict": "说/言",
    "doc": "教",
    "doct": "教",
    "dom": "家/统治",
    "don": "给予",
    "duc": "引导",
    "duct": "引导",
    "dur": "持久/硬",
    "dyn": "力量",
    "equ": "相等",
    "fac": "做/制造",
    "fact": "做/制造",
    "fect": "做/制造",
    "fer": "携带/带来",
    "fid": "信任",
    "fin": "结束/界限",
    "flect": "弯曲",
    "flex": "弯曲",
    "flu": "流动",
    "form": "形状/形成",
    "fort": "强壮",
    "frag": "打破",
    "fract": "打破",
    "fug": "逃跑",
    "fund": "基础/熔化",
    "fus": "倾倒/融合",
    "gen": "产生/种族",
    "geo": "地球/土地",
    "gest": "搬运/带来",
    "grad": "步/级",
    "gress": "步/走",
    "gram": "写/图",
    "graph": "写/画",
    "grat": "感激/令人高兴",
    "grav": "重",
    "greg": "群体",
    "hab": "拥有/居住",
    "hibit": "拿/持",
    "hydr": "水",
    "ject": "投/掷",
    "join": "连接",
    "junct": "连接",
    "jur": "法律/发誓",
    "just": "公正/法律",
    "lab": "劳动",
    "laps": "滑/落",
    "lat": "携带/宽广",
    "lect": "选择/读/讲",
    "leg": "法律/读/选",
    "lev": "举起/轻",
    "liber": "自由",
    "lig": "捆绑/选",
    "liter": "文字/字母",
    "loc": "地方",
    "log": "言/学说",
    "loqu": "说话",
    "locut": "说话",
    "luc": "光",
    "lum": "光",
    "magn": "大",
    "man": "手",
    "mand": "命令",
    "mar": "海",
    "mater": "母",
    "matr": "母",
    "medi": "中间",
    "mem": "记忆",
    "ment": "心智",
    "merg": "沉/没",
    "mers": "沉/没",
    "meter": "测量",
    "metr": "测量",
    "migr": "迁移",
    "min": "小/突出",
    "mir": "惊奇/看",
    "miss": "发送/送出",
    "mit": "发送/送出",
    "mob": "移动",
    "mot": "移动",
    "mov": "移动",
    "mod": "方式/适度",
    "morph": "形状",
    "mort": "死亡",
    "mut": "改变",
    "nat": "出生/自然",
    "nav": "船",
    "nom": "名称/规律",
    "nomin": "名称",
    "norm": "规范/标准",
    "not": "知道/标记",
    "nov": "新",
    "numer": "数字",
    "nunci": "报告/宣布",
    "onym": "名字",
    "oper": "工作/操作",
    "opt": "选择/视觉",
    "ord": "顺序",
    "ori": "升起/起源",
    "pac": "和平",
    "part": "部分",
    "pass": "通过/感受",
    "path": "感受/病",
    "pater": "父",
    "patr": "父/祖国",
    "ped": "脚/儿童",
    "pel": "推动/驱使",
    "puls": "推动/搏动",
    "pend": "悬挂/称重/花费",
    "pens": "悬挂/称重/花费",
    "phil": "爱",
    "phob": "恐惧",
    "phon": "声音",
    "photo": "光",
    "phys": "自然/身体",
    "plac": "使平静/位置",
    "plen": "满/全",
    "plet": "填满",
    "plic": "折叠/重",
    "plur": "多",
    "poli": "城市/政治",
    "pon": "放置",
    "pos": "放置",
    "pop": "人民",
    "port": "搬运/港口",
    "pot": "能力/力量",
    "prec": "价值/祈祷",
    "press": "压",
    "prim": "第一/首要",
    "priv": "私有/剥夺",
    "prob": "证明/测试",
    "prov": "证明/测试",
    "psych": "心理/精神",
    "punct": "点/刺",
    "put": "思考/计算",
    "quer": "询问/寻求",
    "quir": "询问/寻求",
    "quis": "询问/寻求",
    "quest": "询问/寻求",
    "radi": "光线/辐射",
    "rect": "直/正",
    "reg": "统治/规则",
    "rog": "问/要求",
    "rot": "旋转",
    "rupt": "破裂",
    "sacr": "神圣",
    "san": "健康/神圣",
    "sci": "知道/科学",
    "scrib": "写",
    "script": "写",
    "sect": "切/割",
    "sed": "坐",
    "sid": "坐",
    "sess": "坐",
    "sens": "感觉",
    "sent": "感觉",
    "seq": "跟随",
    "secut": "跟随",
    "serv": "服务/保持",
    "sign": "标记/信号",
    "simil": "相似",
    "simul": "相似/同时",
    "sist": "站立",
    "soci": "同伴/社会",
    "sol": "单独/太阳",
    "solv": "松开/解决",
    "solut": "松开/解决",
    "somn": "睡眠",
    "son": "声音",
    "soph": "智慧",
    "spec": "看",
    "spect": "看",
    "spic": "看",
    "spir": "呼吸/精神",
    "spond": "承诺/回应",
    "stat": "站立/状态",
    "stit": "建立/站立",
    "strain": "拉紧",
    "strict": "拉紧/严格",
    "string": "拉紧",
    "stru": "建造",
    "struct": "建造",
    "sumpt": "拿/花费",
    "tact": "接触",
    "tang": "接触",
    "tain": "保持/握住",
    "ten": "保持/握住",
    "techn": "技术/工艺",
    "temp": "时间/调节",
    "tempor": "时间",
    "tend": "伸展/趋向",
    "tens": "伸展/紧张",
    "tent": "伸展/保持",
    "term": "界限/终点",
    "terr": "土地/恐惧",
    "test": "证明/测试",
    "text": "编织/文本",
    "therm": "热",
    "tort": "扭曲",
    "tract": "拉/拖",
    "trib": "给予/分配",
    "trud": "推/闯入",
    "trus": "推/闯入",
    "turb": "搅动/混乱",
    "urb": "城市",
    "vac": "空",
    "vad": "走",
    "vas": "走",
    "val": "价值/强壮",
    "vail": "价值/力量",
    "var": "变化",
    "ven": "来",
    "vent": "来",
    "ver": "真实",
    "verb": "词语",
    "vers": "转",
    "vert": "转",
    "vest": "衣服/授予",
    "vict": "征服/胜利",
    "vinc": "征服/胜利",
    "vid": "看",
    "vis": "看",
    "viv": "活/生命",
    "vit": "生命",
    "voc": "声音/呼唤",
    "vok": "呼唤",
    "volv": "滚动/转",
    "volut": "滚动/转",
    "vor": "吃",
}

# Suffixes: (suffix, meaning, high_precision_for_free_base)
SUFFIXES: List[Tuple[str, str, bool]] = [
    ("ation", "名词后缀(行为/结果)", True),
    ("ition", "名词后缀(行为/状态)", True),
    ("ative", "形容词后缀(有…倾向的)", True),
    ("esque", "形容词后缀(如…风格的)", True),
    ("wards", "副词后缀(向…)", True),
    ("ious", "形容词后缀(充满…的)", True),
    ("eous", "形容词后缀(具有…性质的)", True),
    ("able", "形容词后缀(可…的)", True),
    ("ible", "形容词后缀(可…的)", True),
    ("ance", "名词后缀(性质/状态)", True),
    ("ence", "名词后缀(性质/状态)", True),
    ("ancy", "名词后缀(性质/状态)", True),
    ("ency", "名词后缀(性质/状态)", True),
    ("hood", "名词后缀(时期/身份)", True),
    ("ical", "形容词后缀(…的)", True),
    ("less", "形容词后缀(无…的)", True),
    ("like", "形容词后缀(像…的)", True),
    ("logy", "名词后缀(…学)", True),
    ("ment", "名词后缀(行为/结果)", True),
    ("ness", "名词后缀(性质/状态)", True),
    ("ship", "名词后缀(身份/关系)", True),
    ("some", "形容词后缀(引起…的)", True),
    ("tion", "名词后缀(行为/状态)", True),
    ("sion", "名词后缀(行为/状态)", True),
    ("ward", "形容词/副词后缀(向…)", True),
    ("wise", "副词后缀(方式/方向)", True),
    ("acy", "名词后缀(性质/状态)", True),
    ("age", "名词后缀(集合/状态)", False),
    ("ant", "名词/形容词后缀", False),
    ("ent", "名词/形容词后缀", False),
    ("ary", "形容词/名词后缀", True),
    ("ory", "形容词/名词后缀", True),
    ("ate", "动词/形容词后缀", False),
    ("dom", "名词后缀(领域/状态)", True),
    ("eer", "名词后缀(从事…的人)", True),
    ("ery", "名词后缀(场所/行为)", True),
    ("ful", "形容词后缀(充满…的)", True),
    ("ify", "动词后缀(使…化)", True),
    ("ion", "名词后缀(行为/状态)", True),
    ("ish", "形容词后缀(略带…的)", True),
    ("ism", "名词后缀(主义/现象)", True),
    ("ist", "名词后缀(…者/专家)", True),
    ("ity", "名词后缀(性质/状态)", True),
    ("ive", "形容词后缀(具有…性质的)", True),
    ("ize", "动词后缀(使…化)", True),
    ("ise", "动词后缀(使…化)", True),
    ("ous", "形容词后缀(充满…的)", True),
    ("al", "形容词/名词后缀", False),
    ("ee", "名词后缀(受动者)", False),
    ("er", "名词后缀(人/物)", False),
    ("or", "名词后缀(人/物)", False),
    ("fy", "动词后缀(使…)", False),
    ("ic", "形容词后缀(…的)", False),
    ("ly", "副词后缀(…地)", False),
    ("ty", "名词后缀(性质)", False),
]
SUFFIXES.sort(key=lambda x: -len(x[0]))


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------
def is_empty_json(val: Optional[str]) -> bool:
    if val is None:
        return True
    s = val.strip()
    return s in ("", "[]", "{}", "null")


def is_empty_text(val: Optional[str]) -> bool:
    return val is None or val.strip() == ""


def clean_translation_text(raw: Optional[str], max_len: int = 48) -> str:
    if not raw:
        return ""
    s = raw.replace("\\n", "\n").strip()
    lines = [ln.strip() for ln in s.splitlines() if ln.strip()]
    if not lines:
        return ""
    # Filter out lines that are only bracketed tags or English notes
    clean_lines = []
    for ln in lines:
        if RE_CJK.search(ln):
            clean_lines.append(ln)
    joined = "；".join(clean_lines[:2]) if clean_lines else lines[0]
    if len(joined) > max_len:
        # Trim cleanly at punctuation
        cut = joined[:max_len]
        for sep in ("；", ";", "，", ","):
            idx = cut.rfind(sep)
            if idx >= max_len // 2:
                cut = cut[:idx]
                break
        joined = cut.rstrip("；;，, ")
    return joined


def clean_short_gloss(raw: Optional[str], max_len: int = 16) -> str:
    """Short Chinese gloss without POS prefix, suitable for rem_method."""
    s = clean_translation_text(raw, max_len=60)
    if not s:
        return ""
    s = RE_POS_PREFIX.sub("", s).strip()
    s = RE_BRACKET_TAG.sub("", s).strip()
    parts = re.split(r"[；;，,]", s)
    chosen = []
    total = 0
    for p in parts:
        p = p.strip()
        if not p or not RE_CJK.search(p):
            continue
        if chosen and total + len(p) + 1 > max_len:
            break
        chosen.append(p)
        total += len(p) + 1
        if len(chosen) >= 2:
            break
    if not chosen:
        return s[:max_len].strip()
    return "，".join(chosen)


def extract_pos_translation(raw: Optional[str], target_pos: str, max_len: int = 36) -> str:
    """Extract Chinese translation matching target_pos ('n','v','adj','adv')."""
    if not raw:
        return ""
    s = raw.replace("\\n", "\n").strip()
    lines = [ln.strip() for ln in s.splitlines() if ln.strip()]
    if not lines:
        return ""

    pos_patterns = {
        "n": re.compile(r"^n\.\s*", re.IGNORECASE),
        "v": re.compile(r"^(?:v|vt|vi)\.\s*", re.IGNORECASE),
        "adj": re.compile(r"^(?:adj|a)\.\s*", re.IGNORECASE),
        "adv": re.compile(r"^(?:adv|ad)\.\s*", re.IGNORECASE),
    }
    pat = pos_patterns.get(target_pos)
    matched_lines = []
    if pat:
        for ln in lines:
            if pat.match(ln):
                stripped = pat.sub("", ln).strip()
                if stripped and RE_CJK.search(stripped):
                    matched_lines.append(stripped)

    if matched_lines:
        res = "；".join(matched_lines[:2])
    else:
        # Fallback to first line stripped of POS prefix
        res = RE_POS_PREFIX.sub("", lines[0]).strip()
        if not RE_CJK.search(res):
            res = clean_translation_text(raw, max_len=max_len)
            res = RE_POS_PREFIX.sub("", res).strip()

    res = RE_BRACKET_TAG.sub("", res).strip()
    if len(res) > max_len:
        cut = res[:max_len]
        for sep in ("；", ";", "，", ","):
            idx = cut.rfind(sep)
            if idx >= max_len // 2:
                cut = cut[:idx]
                break
        res = cut.rstrip("；;，, ")
    return res


def parse_exchange_forms(exchange: Optional[str]) -> Set[str]:
    forms: Set[str] = set()
    if not exchange:
        return forms
    for part in exchange.split("/"):
        if ":" in part:
            _, val = part.split(":", 1)
            v = val.strip().lower()
            if v:
                forms.add(v)
    return forms


def is_clean_phrase_translation(cn_raw: str) -> Optional[str]:
    """Return cleaned concise Chinese phrase translation if everyday/clean, else None."""
    if not cn_raw or not RE_CJK.search(cn_raw):
        return None
    if RE_BRACKET_TAG.search(cn_raw):
        return None
    for kw in PHRASE_BAD_KEYWORDS:
        if kw in cn_raw:
            return None
    if "=" in cn_raw or "≈" in cn_raw or "<" in cn_raw or ">" in cn_raw:
        return None

    s = cn_raw.replace("\\n", "\n").strip()
    first_line = ""
    for ln in s.splitlines():
        ln = ln.strip()
        if ln and RE_CJK.search(ln):
            first_line = ln
            break
    if not first_line:
        return None
    if RE_BRACKET_TAG.search(first_line):
        return None

    cleaned = RE_POS_PREFIX.sub("", first_line).strip()
    # Keep at most 2 clauses
    clauses = [c.strip() for c in re.split(r"[；;]", cleaned) if c.strip()]
    if not clauses:
        return None
    res = "；".join(clauses[:2])
    if len(res) > 28 or not RE_CJK.search(res):
        return None
    return res


# ---------------------------------------------------------------------------
# Single-pass ECDICT Loader (Phrases + Single-word Translation Fallback)
# ---------------------------------------------------------------------------
def scan_ecdict(
    empty_phrase_words: Set[str],
    vocab_words: Set[str],
) -> Tuple[Dict[str, List[Dict[str, str]]], Dict[str, str]]:
    """
    Single pass over ecdict.csv:
    1) Collect clean everyday 2-3 word phrases for words in empty_phrase_words.
    2) Build single-word translation map for synonym Chinese fallback.
    """
    # Per target word: min-heap of (score, en, cn), capped at 12
    phrase_heaps: Dict[str, List[Tuple[float, str, str]]] = defaultdict(list)
    seen_per_word: Dict[str, Set[str]] = defaultdict(set)
    ecdict_trans: Dict[str, str] = {}

    if not ECDICT_PATH.exists():
        print(f"[WARN] {ECDICT_PATH} not found; skipping ECDICT scan.")
        return {}, {}

    with ECDICT_PATH.open("r", encoding="utf-8", errors="ignore", newline="") as f:
        reader = csv.DictReader(f)
        for row in reader:
            w = (row.get("word") or "").strip()
            if not w:
                continue
            trans = row.get("translation") or ""
            if not trans:
                continue

            # Single lowercase word -> record translation for synonym fallback
            if " " not in w:
                wl = w.lower()
                if wl == w and RE_ASCII_WORD.match(wl) and wl not in ecdict_trans:
                    if RE_CJK.search(trans):
                        ecdict_trans[wl] = trans
                continue

            # 2-3 word pure lowercase phrase
            if len(w) > 32 or not RE_PHRASE.match(w):
                continue

            tokens = w.split(" ")
            # Quick check: at least one token must be in empty_phrase_words
            hit_tokens = [t for t in tokens if t in empty_phrase_words]
            if not hit_tokens:
                continue

            cn = is_clean_phrase_translation(trans)
            if not cn:
                continue

            # Ensure all tokens look like real common words (in vocab or stopwords)
            in_vocab_cnt = sum(1 for t in tokens if (t in vocab_words or t in STOPWORDS))
            if in_vocab_cnt < len(tokens):
                continue

            # Score: higher is better (prefer 2-word, shorter, tagged/frequent, head position)
            has_tag = 1.0 if (row.get("tag") or "").strip() else 0.0
            bnc_raw = (row.get("bnc") or "").strip()
            frq_raw = (row.get("frq") or "").strip()
            has_freq = 1.0 if ((bnc_raw.isdigit() and int(bnc_raw) > 0) or (frq_raw.isdigit() and int(frq_raw) > 0)) else 0.0
            base_score = (
                (3.0 if len(tokens) == 2 else 1.5)
                + has_tag * 2.5
                + has_freq * 2.0
                - len(w) * 0.08
                - len(cn) * 0.04
            )

            for idx, tok in enumerate(tokens):
                if tok not in empty_phrase_words:
                    continue
                # For stopwords, only attach if phrase starts with it or is 2-word
                if tok in STOPWORDS and len(tokens) > 2:
                    continue
                if w in seen_per_word[tok]:
                    continue
                seen_per_word[tok].add(w)
                score = base_score + (0.8 if idx == 0 else 0.0)
                heap = phrase_heaps[tok]
                if len(heap) < 12:
                    heapq.heappush(heap, (score, w, cn))
                elif score > heap[0][0]:
                    heapq.heapreplace(heap, (score, w, cn))

    phrases_result: Dict[str, List[Dict[str, str]]] = {}
    for tok, heap in phrase_heaps.items():
        top = sorted(heap, key=lambda x: (-x[0], len(x[1]), x[1]))
        selected: List[Dict[str, str]] = []
        used_en: Set[str] = set()
        for _, en, cn in top:
            if en in used_en:
                continue
            used_en.add(en)
            selected.append({"en": en, "cn": cn})
            if len(selected) >= 3:
                break
        if selected:
            phrases_result[tok] = selected

    return phrases_result, ecdict_trans


# ---------------------------------------------------------------------------
# WordNet Enrichment: Synonyms & Related/Derived Words
# ---------------------------------------------------------------------------
def build_synonyms(
    word_lower: str,
    word_trans: str,
    exchange_forms: Set[str],
    vocab_trans: Dict[str, str],
    ecdict_trans: Dict[str, str],
) -> Optional[List[Dict[str, object]]]:
    if not RE_ASCII_WORD.match(word_lower):
        return None
    synsets = wn.synsets(word_lower)
    if not synsets:
        return None

    exclude = {word_lower} | exchange_forms
    # Group synsets by mapped POS
    by_pos: Dict[str, list] = defaultdict(list)
    for syn in synsets:
        p = WN_POS_MAP.get(syn.pos())
        if p:
            by_pos[p].append(syn)

    groups: List[Dict[str, object]] = []
    used_words_global: Set[str] = set()

    for p in sorted(by_pos.keys(), key=lambda x: POS_ORDER.get(x, 9)):
        if len(groups) >= 3:
            break
        # Collect candidate synonyms ranked by: in vocab_trans, earlier synset
        scored: Dict[str, Tuple[int, int]] = {}
        for syn_idx, syn in enumerate(by_pos[p][:6]):
            for lem in syn.lemmas():
                cand = lem.name().lower()
                if "_" in cand or not RE_ASCII_WORD.match(cand):
                    continue
                if cand in exclude or cand in used_words_global:
                    continue
                in_vocab = 0 if cand in vocab_trans else (1 if cand in ecdict_trans else 2)
                if in_vocab == 2:
                    continue
                rank = (in_vocab, syn_idx)
                if cand not in scored or rank < scored[cand]:
                    scored[cand] = rank

        if not scored:
            continue

        top_syns = [w for w, _ in sorted(scored.items(), key=lambda kv: (kv[1][0], kv[1][1], kv[0]))[:5]]
        if not top_syns:
            continue

        tran = extract_pos_translation(word_trans, p)
        if not tran:
            tran = extract_pos_translation(ecdict_trans.get(word_lower, ""), p)
        if not tran:
            # Fallback to first synonym's translation
            first_raw = vocab_trans.get(top_syns[0]) or ecdict_trans.get(top_syns[0], "")
            tran = extract_pos_translation(first_raw, p)
        if not tran:
            continue

        groups.append({"pos": p, "tran": tran, "words": top_syns})
        used_words_global.update(top_syns)

    return groups if groups else None


def build_rel_words(
    word_lower: str,
    vocab_trans: Dict[str, str],
) -> Optional[List[Dict[str, object]]]:
    if not RE_ASCII_WORD.match(word_lower):
        return None
    synsets = wn.synsets(word_lower)
    if not synsets:
        return None

    # 1-hop: derivationally_related_forms + pertainyms on exact matching lemma
    rel_by_pos: Dict[str, Dict[str, str]] = defaultdict(dict)
    one_hop_lemmas = []

    for syn in synsets:
        for lem in syn.lemmas():
            if lem.name().lower() != word_lower:
                continue
            for rel in lem.derivationally_related_forms() + lem.pertainyms():
                rw = rel.name().lower()
                if rw == word_lower or "_" in rw or not RE_ASCII_WORD.match(rw):
                    continue
                one_hop_lemmas.append(rel)
                if rw in vocab_trans:
                    p = WN_POS_MAP.get(rel.synset().pos())
                    if p and rw not in rel_by_pos[p]:
                        tran = extract_pos_translation(vocab_trans[rw], p, max_len=40)
                        if tran:
                            rel_by_pos[p][rw] = tran

    # 2-hop sibling derivatives sharing a >=4-char stem prefix (e.g. creation -> create -> creative)
    min_prefix = 4 if len(word_lower) >= 5 else 3
    prefix_key = word_lower[:min_prefix]
    for mid_lem in one_hop_lemmas[:12]:
        mid_w = mid_lem.name().lower()
        if not mid_w.startswith(prefix_key):
            continue
        for rel2 in mid_lem.derivationally_related_forms() + mid_lem.pertainyms():
            rw2 = rel2.name().lower()
            if rw2 == word_lower or "_" in rw2 or not RE_ASCII_WORD.match(rw2):
                continue
            if not rw2.startswith(prefix_key):
                continue
            if rw2 in vocab_trans:
                p = WN_POS_MAP.get(rel2.synset().pos())
                if p and rw2 not in rel_by_pos[p]:
                    tran = extract_pos_translation(vocab_trans[rw2], p, max_len=40)
                    if tran:
                        rel_by_pos[p][rw2] = tran

    if not rel_by_pos:
        return None

    groups: List[Dict[str, object]] = []
    for p in sorted(rel_by_pos.keys(), key=lambda x: POS_ORDER.get(x, 9)):
        if len(groups) >= 4:
            break
        items = [{"word": w, "tran": t} for w, t in sorted(rel_by_pos[p].items())[:5]]
        if items:
            groups.append({"pos": p, "words": items})

    return groups if groups else None


# ---------------------------------------------------------------------------
# Morphological Decomposition (rem_method)
# ---------------------------------------------------------------------------
def _find_root(stem: str) -> Optional[Tuple[str, str]]:
    """Match stem against ROOTS (exact, or dropping trailing connecting vowel i/o/e/a)."""
    if stem in ROOTS:
        return stem, ROOTS[stem]
    if len(stem) >= 4 and stem[-1] in ("i", "o", "e", "a") and stem[:-1] in ROOTS:
        r = stem[:-1]
        return r, ROOTS[r]
    return None


def _match_base_in_vocab(
    stem: str,
    suf: str,
    vocab_trans: Dict[str, str],
) -> Optional[str]:
    """Match stem before a suffix against a real base word in vocab_trans."""
    if len(stem) < 4:
        return None
    if stem in vocab_trans:
        return stem
    # Silent-e drop before vowel suffix (e.g., create -> creative)
    if suf and suf[0] in "aeiouy" and (stem + "e") in vocab_trans:
        return stem + "e"
    # y -> i change (e.g., happy -> happiness)
    if stem.endswith("i") and (stem[:-1] + "y") in vocab_trans:
        return stem[:-1] + "y"
    # Doubled final consonant (e.g., big -> bigger / begin -> beginner)
    if len(stem) >= 5 and stem[-1] == stem[-2] and stem[:-1] in vocab_trans:
        return stem[:-1]
    return None


def _is_wn_related(word_a: str, word_b: str) -> bool:
    """Check if word_a and word_b are derivationally/pertainym related in WordNet."""
    for syn in wn.synsets(word_a):
        for lem in syn.lemmas():
            if lem.name().lower() != word_a:
                continue
            for rel in lem.derivationally_related_forms() + lem.pertainyms():
                if rel.name().lower() == word_b:
                    return True
    return False


def build_rem_method(
    word_lower: str,
    word_trans: str,
    vocab_trans: Dict[str, str],
) -> Optional[str]:
    if len(word_lower) < 5 or not RE_ASCII_WORD.match(word_lower):
        return None

    gloss = clean_short_gloss(word_trans)
    if not gloss:
        return None

    # --- Pass 1: Classical Latin/Greek morpheme decomposition ---
    # 1a) prefix + root + suffix
    for pref, p_mean, _ in PREFIXES:
        if not word_lower.startswith(pref):
            continue
        rem1 = word_lower[len(pref):]
        if len(rem1) < 3:
            continue
        # prefix + root (exact)
        rm = _find_root(rem1)
        if rm:
            r_str, r_mean = rm
            return f"{pref}-({p_mean}) + {r_str}({r_mean}) → {gloss}"
        # prefix + root + suffix
        for suf, s_mean, _ in SUFFIXES:
            if rem1.endswith(suf) and len(rem1) - len(suf) >= 3:
                mid = rem1[: -len(suf)]
                rm2 = _find_root(mid)
                if rm2:
                    r_str, r_mean = rm2
                    return f"{pref}-({p_mean}) + {r_str}({r_mean}) + -{suf}({s_mean}) → {gloss}"

    # 1b) root + suffix
    for suf, s_mean, _ in SUFFIXES:
        if word_lower.endswith(suf) and len(word_lower) - len(suf) >= 3:
            stem = word_lower[: -len(suf)]
            rm = _find_root(stem)
            if rm:
                r_str, r_mean = rm
                return f"{r_str}({r_mean}) + -{suf}({s_mean}) → {gloss}"

    # --- Pass 2: Productive English affix + real vocab base word ---
    # 2a) prefix + base + suffix
    for pref, p_mean, p_hp in PREFIXES:
        if not p_hp or not word_lower.startswith(pref):
            continue
        rem1 = word_lower[len(pref):]
        if len(rem1) < 6:
            continue
        for suf, s_mean, s_hp in SUFFIXES:
            if not s_hp or not rem1.endswith(suf):
                continue
            mid = rem1[: -len(suf)]
            base = _match_base_in_vocab(mid, suf, vocab_trans)
            if base and base != word_lower:
                b_gloss = clean_short_gloss(vocab_trans.get(base, ""), max_len=10)
                if b_gloss:
                    return f"{pref}-({p_mean}) + {base}({b_gloss}) + -{suf}({s_mean}) → {gloss}"

    # 2b) prefix + base_word
    for pref, p_mean, p_hp in PREFIXES:
        if not word_lower.startswith(pref):
            continue
        base = word_lower[len(pref):]
        if len(base) < 4 or base not in vocab_trans or base == word_lower:
            continue
        if p_hp or _is_wn_related(word_lower, base):
            b_gloss = clean_short_gloss(vocab_trans.get(base, ""), max_len=10)
            if b_gloss:
                return f"{pref}-({p_mean}) + {base}({b_gloss}) → {gloss}"

    # 2c) base_word + suffix
    for suf, s_mean, s_hp in SUFFIXES:
        if not word_lower.endswith(suf):
            continue
        stem = word_lower[: -len(suf)]
        base = _match_base_in_vocab(stem, suf, vocab_trans)
        if not base or base == word_lower:
            continue
        if s_hp or _is_wn_related(word_lower, base):
            b_gloss = clean_short_gloss(vocab_trans.get(base, ""), max_len=10)
            if b_gloss:
                return f"{base}({b_gloss}) + -{suf}({s_mean}) → {gloss}"

    return None


# ---------------------------------------------------------------------------
# Distractors via RapidFuzz (Length Buckets, |len diff| <= 2)
# ---------------------------------------------------------------------------
def build_all_distractors(
    empty_dist_rows: List[Tuple[int, str, str]],
    all_words_info: Dict[str, Tuple[str, str, Set[str]]],
) -> Dict[int, str]:
    """
    all_words_info[word_lower] = (display_word, concise_trans, exchange_forms)
    Returns {row_id: distractors_json_str}
    """
    # Build length buckets of valid distractor candidates
    by_len: Dict[int, List[str]] = defaultdict(list)
    # Reverse exchange map so if A lists B in exchange, B also excludes A
    reverse_ex: Dict[str, Set[str]] = defaultdict(set)
    for wl, (_, trans, ex_forms) in all_words_info.items():
        if trans:
            by_len[len(wl)].append(wl)
        for ef in ex_forms:
            reverse_ex[ef].add(wl)

    # Pre-build combined candidate pools for each length L (L-2 .. L+2)
    pool_cache: Dict[int, List[str]] = {}

    def get_pool(length: int) -> List[str]:
        if length not in pool_cache:
            pool: List[str] = []
            for dl in range(max(1, length - 2), length + 3):
                pool.extend(by_len.get(dl, ()))
            pool_cache[length] = pool
        return pool_cache[length]

    results: Dict[int, str] = {}
    for row_id, wl, _ in empty_dist_rows:
        pool = get_pool(len(wl))
        if len(pool) < 4:
            continue

        _, self_trans, self_ex = all_words_info[wl]
        exclude = {wl} | self_ex | reverse_ex.get(wl, set())
        # Also exclude trivial plural/past if not listed in exchange
        exclude.add(wl + "s")
        exclude.add(wl + "es")
        exclude.add(wl + "ed")
        exclude.add(wl + "ing")
        if wl.endswith("s") and len(wl) > 3:
            exclude.add(wl[:-1])

        matches = process.extract(
            wl,
            pool,
            scorer=fuzz.ratio,
            processor=None,
            limit=16,
        )

        picked: List[Dict[str, str]] = []
        used_trans: Set[str] = {self_trans} if self_trans else set()
        for cand_wl, _score, _idx in matches:
            if cand_wl in exclude:
                continue
            disp, c_trans, _ = all_words_info[cand_wl]
            if not c_trans or c_trans in used_trans:
                continue
            picked.append({"word": disp, "translation": c_trans})
            used_trans.add(c_trans)
            if len(picked) >= 3:
                break

        if len(picked) == 3:
            results[row_id] = json.dumps(picked, ensure_ascii=False, separators=(",", ":"))

    return results


# ---------------------------------------------------------------------------
# Main Pipeline
# ---------------------------------------------------------------------------
def main() -> None:
    t0 = time.perf_counter()

    if not DB_PATH.exists():
        print(f"[ERROR] Database not found: {DB_PATH}")
        sys.exit(1)

    # Verify offline WordNet works without downloading
    if not wn.synsets("good"):
        print("[ERROR] Local NLTK WordNet corpus is not available.")
        sys.exit(1)

    # 1. Backup to system temp directory
    ts = datetime.now(timezone.utc).strftime("%Y%m%d_%H%M%S")
    backup_path = Path(tempfile.gettempdir()) / f"vocab_v2_backup_{ts}.db"
    shutil.copy2(DB_PATH, backup_path)
    print(f"[1/6] Backup created: {backup_path} ({backup_path.stat().st_size:,} bytes)")

    conn = sqlite3.connect(str(DB_PATH))
    conn.row_factory = sqlite3.Row
    cur = conn.cursor()

    # Load all words
    rows = cur.execute(
        """
        SELECT id, word, word_lower, translation, exchange,
               phrases_json, synonyms_json, rel_words_json, rem_method, distractors_json
        FROM words
        ORDER BY id
        """
    ).fetchall()
    total_words = len(rows)
    print(f"[2/6] Loaded {total_words:,} words from {DB_PATH.name}")

    fields = ("phrases_json", "synonyms_json", "rel_words_json", "rem_method", "distractors_json")
    before_filled = {f: 0 for f in fields}

    vocab_trans: Dict[str, str] = {}
    all_words_info: Dict[str, Tuple[str, str, Set[str]]] = {}

    empty_phrases: List[Tuple[int, str]] = []
    empty_synonyms: List[Tuple[int, str, str, Set[str]]] = []
    empty_rel: List[Tuple[int, str]] = []
    empty_rem: List[Tuple[int, str, str]] = []
    empty_dist: List[Tuple[int, str, str]] = []

    for r in rows:
        rid = r["id"]
        w = r["word"]
        wl = (r["word_lower"] or w).strip().lower()
        trans = r["translation"] or ""
        ex_forms = parse_exchange_forms(r["exchange"])

        if wl not in vocab_trans or (not vocab_trans[wl] and trans):
            vocab_trans[wl] = trans
        concise_trans = clean_translation_text(trans, max_len=48)
        all_words_info[wl] = (w, concise_trans, ex_forms)

        if not is_empty_json(r["phrases_json"]):
            before_filled["phrases_json"] += 1
        else:
            empty_phrases.append((rid, wl))

        if not is_empty_json(r["synonyms_json"]):
            before_filled["synonyms_json"] += 1
        else:
            empty_synonyms.append((rid, wl, trans, ex_forms))

        if not is_empty_json(r["rel_words_json"]):
            before_filled["rel_words_json"] += 1
        else:
            empty_rel.append((rid, wl))

        if not is_empty_text(r["rem_method"]):
            before_filled["rem_method"] += 1
        else:
            empty_rem.append((rid, wl, trans))

        if not is_empty_json(r["distractors_json"]):
            before_filled["distractors_json"] += 1
        else:
            empty_dist.append((rid, wl, trans))

    # 2. Single-pass ECDICT scan for phrases + fallback single-word translations
    t_ec = time.perf_counter()
    empty_phrase_word_set = {wl for _, wl in empty_phrases}
    vocab_word_set = set(vocab_trans.keys())
    phrases_map, ecdict_trans = scan_ecdict(empty_phrase_word_set, vocab_word_set)
    print(
        f"[3/6] ECDICT scanned in {time.perf_counter() - t_ec:.1f}s "
        f"(phrases matched: {len(phrases_map):,}, single-word trans: {len(ecdict_trans):,})"
    )

    # 3. Compute updates for all 5 fields
    t_wn = time.perf_counter()
    upd_phrases: List[Tuple[str, int]] = []
    for rid, wl in empty_phrases:
        ph = phrases_map.get(wl)
        if ph:
            upd_phrases.append((json.dumps(ph, ensure_ascii=False, separators=(",", ":")), rid))

    upd_synonyms: List[Tuple[str, int]] = []
    for rid, wl, trans, ex_forms in empty_synonyms:
        syns = build_synonyms(wl, trans, ex_forms, vocab_trans, ecdict_trans)
        if syns:
            upd_synonyms.append((json.dumps(syns, ensure_ascii=False, separators=(",", ":")), rid))

    upd_rel: List[Tuple[str, int]] = []
    for rid, wl in empty_rel:
        rels = build_rel_words(wl, vocab_trans)
        if rels:
            upd_rel.append((json.dumps(rels, ensure_ascii=False, separators=(",", ":")), rid))

    upd_rem: List[Tuple[str, int]] = []
    for rid, wl, trans in empty_rem:
        rm = build_rem_method(wl, trans, vocab_trans)
        if rm:
            upd_rem.append((rm, rid))

    print(
        f"[4/6] WordNet + morphology done in {time.perf_counter() - t_wn:.1f}s "
        f"(phrases +{len(upd_phrases):,}, synonyms +{len(upd_synonyms):,}, "
        f"rel_words +{len(upd_rel):,}, rem_method +{len(upd_rem):,})"
    )

    # 4. Distractors via RapidFuzz
    t_rf = time.perf_counter()
    dist_map = build_all_distractors(empty_dist, all_words_info)
    upd_dist: List[Tuple[str, int]] = [(val, rid) for rid, val in dist_map.items()]
    print(
        f"[5/6] RapidFuzz distractors done in {time.perf_counter() - t_rf:.1f}s "
        f"(distractors +{len(upd_dist):,})"
    )

    # Track IDs that received multiple updates for clean sampling
    enriched_counts: Dict[int, int] = defaultdict(int)
    for _, rid in upd_phrases:
        enriched_counts[rid] += 1
    for _, rid in upd_synonyms:
        enriched_counts[rid] += 1
    for _, rid in upd_rel:
        enriched_counts[rid] += 1
    for _, rid in upd_rem:
        enriched_counts[rid] += 1
    for _, rid in upd_dist:
        enriched_counts[rid] += 1

    # 5. Apply in-place fill-empty-only UPDATEs in a transaction
    with conn:
        if upd_phrases:
            cur.executemany(
                "UPDATE words SET phrases_json = ? WHERE id = ? AND (phrases_json IS NULL OR TRIM(phrases_json) IN ('', '[]', '{}', 'null'))",
                upd_phrases,
            )
        if upd_synonyms:
            cur.executemany(
                "UPDATE words SET synonyms_json = ? WHERE id = ? AND (synonyms_json IS NULL OR TRIM(synonyms_json) IN ('', '[]', '{}', 'null'))",
                upd_synonyms,
            )
        if upd_rel:
            cur.executemany(
                "UPDATE words SET rel_words_json = ? WHERE id = ? AND (rel_words_json IS NULL OR TRIM(rel_words_json) IN ('', '[]', '{}', 'null'))",
                upd_rel,
            )
        if upd_rem:
            cur.executemany(
                "UPDATE words SET rem_method = ? WHERE id = ? AND (rem_method IS NULL OR TRIM(rem_method) = '')",
                upd_rem,
            )
        if upd_dist:
            cur.executemany(
                "UPDATE words SET distractors_json = ? WHERE id = ? AND (distractors_json IS NULL OR TRIM(distractors_json) IN ('', '[]', '{}', 'null'))",
                upd_dist,
            )

        # Update metadata
        meta_cols = [c[1] for c in cur.execute("PRAGMA table_info(metadata)").fetchall()]
        k_col, v_col = meta_cols[0], meta_cols[1]
        now_iso = datetime.now(timezone.utc).isoformat()
        cur.execute(f"UPDATE metadata SET {v_col} = ? WHERE {k_col} = 'schema_version'", ("3",))
        cur.execute(f"UPDATE metadata SET {v_col} = ? WHERE {k_col} = 'built_at'", (now_iso,))

    # 6. ANALYZE and VACUUM
    print("[6/6] Running ANALYZE and VACUUM...")
    conn.execute("ANALYZE")
    conn.execute("VACUUM")

    # -----------------------------------------------------------------------
    # Verification Summary
    # -----------------------------------------------------------------------
    cnt, min_id, max_id = cur.execute("SELECT COUNT(*), MIN(id), MAX(id) FROM words").fetchone()
    meta_cols = [c[1] for c in cur.execute("PRAGMA table_info(metadata)").fetchall()]
    schema_ver = cur.execute(
        f"SELECT {meta_cols[1]} FROM metadata WHERE {meta_cols[0]} = 'schema_version'"
    ).fetchone()[0]

    after_filled: Dict[str, int] = {}
    for f in fields:
        if f == "rem_method":
            after_filled[f] = cur.execute(
                "SELECT COUNT(*) FROM words WHERE rem_method IS NOT NULL AND TRIM(rem_method) != ''"
            ).fetchone()[0]
        else:
            after_filled[f] = cur.execute(
                f"SELECT COUNT(*) FROM words WHERE {f} IS NOT NULL AND TRIM({f}) NOT IN ('', '[]', '{{}}', 'null')"
            ).fetchone()[0]

    # Pick 3 representative words that were newly enriched across the most fields
    sample_ids = [
        rid for rid, _ in sorted(enriched_counts.items(), key=lambda kv: (-kv[1], kv[0]))[:3]
    ]
    samples = []
    for sid in sample_ids:
        row = cur.execute(
            """
            SELECT id, word, translation, phrases_json, synonyms_json, rel_words_json, rem_method, distractors_json
            FROM words WHERE id = ?
            """,
            (sid,),
        ).fetchone()
        if row:
            samples.append(row)

    conn.close()

    final_size = DB_PATH.stat().st_size
    elapsed = time.perf_counter() - t0

    print("\n================ VERIFICATION REPORT (v2 -> v3) ================")
    print(f"words count   : {cnt:,}  (MIN(id)={min_id}, MAX(id)={max_id})")
    print(f"schema_version: {schema_ver}")
    print(f"final DB size : {final_size / (1024 * 1024):.2f} MB ({final_size:,} bytes)")
    print(f"elapsed time  : {elapsed:.1f}s")
    print("\nCoverage Comparison (Before -> After):")
    print(f"{'Field':<18} {'Before':>16} {'After':>16} {'Delta':>10}")
    print("-" * 64)
    for f in fields:
        b = before_filled[f]
        a = after_filled[f]
        d = a - b
        print(
            f"{f:<18} {b:>7,} ({b/cnt*100:5.1f}%)  {a:>7,} ({a/cnt*100:5.1f}%)  +{d:>7,}"
        )

    print("\nSampled Enriched Entries (3):")
    for row in samples:
        print(f"\n--- [{row['id']}] {row['word']} ({clean_translation_text(row['translation'], 36)}) ---")
        print(f"  phrases_json    : {row['phrases_json']}")
        print(f"  synonyms_json   : {row['synonyms_json']}")
        print(f"  rel_words_json  : {row['rel_words_json']}")
        print(f"  rem_method      : {row['rem_method']}")
        print(f"  distractors_json: {row['distractors_json']}")
    print("================================================================")


if __name__ == "__main__":
    main()
