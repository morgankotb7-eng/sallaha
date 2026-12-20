#!/usr/bin/env python3
"""Reference mirror of Sallaha's intent matcher (Find-SallahaIntent in Sallaha.Core.psm1).
Same algorithm, same vocab.json, same fixtures. Used to measure accuracy without Windows.
Usage: python3 -I tools/intent_eval.py app/config/vocab.json tests/fixtures/intent_cases.json
"""
import json, sys, unicodedata

TASHKEEL = set(range(0x064B, 0x0653)) | {0x0670}
CHARMAP = {0x0622: 0x0627, 0x0623: 0x0627, 0x0625: 0x0627, 0x0671: 0x0627,
           0x0629: 0x0647, 0x0649: 0x064A, 0x0624: 0x0648, 0x0626: 0x064A}
PREFIXES = ["وال", "بال", "فال", "كال",
            "لل", "ال", "و", "ف", "ب", "ل"]


def normalize(text):
    out = []
    for ch in text.lower():
        c = ord(ch)
        if c in TASHKEEL or c == 0x0640:
            continue
        if 0x0660 <= c <= 0x0669:
            ch = chr(c - 0x0660 + 48)
        elif 0x06F0 <= c <= 0x06F9:
            ch = chr(c - 0x06F0 + 48)
        elif c in CHARMAP:
            ch = chr(CHARMAP[c])
        cat = unicodedata.category(ch)
        out.append(ch if (cat[0] in ('L', 'N')) else ' ')
    return ' '.join(''.join(out).split())


def stem(tok):
    for p in PREFIXES:
        if tok.startswith(p) and len(tok) - len(p) >= 3:
            return tok[len(p):]
    return tok


def lev(a, b):
    if abs(len(a) - len(b)) > 1:
        return 2
    prev = list(range(len(b) + 1))
    for i, ca in enumerate(a, 1):
        cur = [i]
        for j, cb in enumerate(b, 1):
            cur.append(min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + (ca != cb)))
        prev = cur
    return prev[-1]


class Doc:
    def __init__(self, text):
        self.tokens = normalize(text).split()
        self.stems = [stem(t) for t in self.tokens]
        self.set = set(self.tokens) | set(self.stems)
        self.p = ' ' + ' '.join(self.tokens) + ' '
        self.p2 = ' ' + ' '.join(self.stems) + ' '

    def has(self, term, fuzzy=False):
        t = normalize(term)
        if not t:
            return False
        parts = t.split()
        if len(parts) == 1:
            if t in self.set or stem(t) in self.set:
                return True
            if fuzzy and len(t) >= 6:
                return any(len(x) >= 5 and abs(len(x) - len(t)) <= 1 and x[0] == t[0] and lev(x, t) <= 1 for x in self.tokens)
            return False
        if (' ' + t + ' ') in self.p:
            return True
        return (' ' + ' '.join(stem(x) for x in parts) + ' ') in self.p2


def match(text, vocab):
    d = Doc(text[:300])
    generic = vocab.get('genericSymptoms', [])
    generic_hit = any(d.has(g) for g in generic)
    gnorm = set(normalize(g) for g in generic)
    scores = {}
    for name, it in vocab['intents'].items():
        s = 0
        subj = any(d.has(x, fuzzy=True) for x in it.get('subjects', []))
        if subj:
            s += 3
        syms = [x for x in it.get('symptoms', []) if d.has(x)]
        if not subj:
            syms = [x for x in syms if normalize(x) not in gnorm]
        if syms:
            s += 2
        elif subj and generic_hit:
            s += 1
        if any(d.has(x) for x in it.get('phrases', [])):
            s += 4
        if any(d.has(x) for x in it.get('negatives', [])):
            s -= 3
        scores[name] = s
    ranked = sorted(scores.items(), key=lambda kv: (-kv[1], kv[0]))
    th, gap = vocab.get('threshold', 2), vocab.get('ambiguityGap', 1)
    top, second = ranked[0], ranked[1]
    if top[1] < th:
        return 'unknown', ranked[:3], 'unknown'
    if second[1] >= th and top[1] - second[1] < gap:
        return top[0], ranked[:3], 'ambiguous'
    return top[0], ranked[:3], 'match'


def main():
    vocab = json.load(open(sys.argv[1], encoding='utf-8'))
    cases = json.load(open(sys.argv[2], encoding='utf-8'))
    ok = amb = 0
    for c in cases:
        intent, ranked, status = match(c['text'], vocab)
        # ambiguous counts as correct only if the expected intent is among the 2 choices shown
        shown = [ranked[0][0], ranked[1][0]] if status == 'ambiguous' else [intent]
        good = c['expect'] in shown
        if status == 'ambiguous':
            amb += 1
        ok += good
        if not good or '-v' in sys.argv:
            print(('OK  ' if good else 'FAIL'), status.ljust(9), c['expect'].ljust(8), '->', intent.ljust(8), ranked, '|', c['text'])
    print(f"\nAccuracy: {ok}/{len(cases)} = {100*ok/len(cases):.1f}%  (ambiguous shown as 2 choices: {amb})")


def score(d, it, generic_hit, gnorm):
    s = 0
    subj = any(d.has(x, fuzzy=True) for x in it.get('subjects', []))
    if subj:
        s += 3
    syms = [x for x in it.get('symptoms', []) if d.has(x)]
    if not subj:
        syms = [x for x in syms if normalize(x) not in gnorm]
    if syms:
        s += 2
    elif subj and generic_hit:
        s += 1
    if any(d.has(x) for x in it.get('phrases', [])):
        s += 4
    if any(d.has(x) for x in it.get('negatives', [])):
        s -= 3
    return s


def route(text, vocab, tickets, howto):
    """Mirror of Find-SallahaIntent with -Tickets and -HowTo: returns 'ticket:x' / 'howto:x' / 'playbook:p' / 'unknown'."""
    d = Doc(text[:300])
    generic = vocab.get('genericSymptoms', [])
    generic_hit = any(d.has(g) for g in generic)
    gnorm = set(normalize(g) for g in generic)
    ranked = sorted(((n, score(d, it, generic_hit, gnorm)) for n, it in vocab['intents'].items()), key=lambda kv: (-kv[1], kv[0]))
    th = vocab.get('threshold', 2)
    top = ranked[0]
    best = None
    for kind, st in (('howto', howto), ('ticket', tickets)):
        for i in sorted(st):
            sc = score(d, st[i], generic_hit, gnorm)
            if best is None or sc > best[2]:
                best = (kind, i, sc)
    if best and best[2] >= max(th, 3) and best[2] > top[1]:
        return best[0] + ':' + best[1]
    if top[1] < th:
        return 'unknown'
    return 'playbook:' + vocab['intents'][top[0]]['playbook']


def main_all():
    vocab = json.load(open('app/config/vocab.json', encoding='utf-8'))
    tickets = json.load(open('app/config/tickets.json', encoding='utf-8'))['topics']
    howto = json.load(open('app/config/howto.json', encoding='utf-8'))['answers']
    bad = tot = 0
    for f in sys.argv[2:]:
        for c in json.load(open(f, encoding='utf-8')):
            tot += 1
            got = route(c['text'], vocab, tickets, howto)
            if got != c['expect']:
                bad += 1
                print('MISS', c['expect'], '->', got, '|', c['text'])
    print(f"ticket routing: {tot - bad}/{tot}")


if __name__ == '__main__':
    if len(sys.argv) > 1 and sys.argv[1] == '--all':
        main_all()
    else:
        main()
