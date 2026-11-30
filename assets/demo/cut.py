"""Post-process the demo cast: speed up model wait windows, hide the local username, fix NBSP glyphs.

Usage: python3 -I assets/demo/cut.py IN.cast MARKS OUT.cast [CARD.txt]
MARKS holds lines "<start> <end>" (and one "end <t>" to cut the tail) in seconds from the start of the recording: spans where
Claude is working. Each span plays at SPEED, except its last KEEP seconds, so the answer
appears at normal pace. The username (and its home path) is replaced with a same-length
placeholder so terminal layout is unchanged.
"""
import json, os, sys

SPEED, KEEP, CARD_HOLD = 8.0, 2.0, 6.0

def remap(t, spans):
    out, prev = 0.0, 0.0
    for a, b in spans:
        fast_end = max(a, b - KEEP)
        if t <= a:
            break
        out += a - prev
        if t <= fast_end:
            return out + (t - a) / SPEED
        out += (fast_end - a) / SPEED
        prev = fast_end
    return out + (t - prev)

def main(src, marks, dst, card=None):
    user = os.environ.get("USER", "")
    mask = ("demo-user" + "0" * len(user))[: len(user)] if len(user) >= 4 else None
    rows = [l.split() for l in open(marks) if l.strip()]
    end = next((float(r[1]) for r in rows if r[0] == "end"), float("inf"))
    spans = sorted((float(a), float(b)) for a, b in (r for r in rows if r[0] != "end"))
    lines = open(src, encoding="utf-8").read().splitlines()
    head = json.loads(lines[0])
    v3 = head.get("version") == 3
    t, prev_new, out = 0.0, 0.0, [json.dumps(head)]
    for l in lines[1:]:
        if not l.strip() or l.startswith("#"):
            continue
        ev = json.loads(l)
        t = t + ev[0] if v3 else ev[0]
        if t > end:
            break
        new = remap(t, spans)
        if isinstance(ev[2], str):
            # agg draws U+00A0 (Claude Code pads markers with it) as a visible glyph
            ev[2] = ev[2].replace("\xa0", " ")
            if mask:
                ev[2] = ev[2].replace(user, mask)
        ev[0] = round(new - prev_new, 6) if v3 else round(new, 6)
        prev_new = new
        out.append(json.dumps(ev, ensure_ascii=False))
    if card:  # end card: clear the screen, show the card, hold it CARD_HOLD seconds
        txt = open(card, encoding="utf-8").read().replace("\n", "\r\n")
        evs = [[0.8, "o", "\x1b[2J\x1b[H\x1b[?25l" + txt], [CARD_HOLD, "o", ""]]
        t_end = prev_new
        for d, code, data in evs:
            t_end += d
            out.append(json.dumps([d if v3 else round(t_end, 6), code, data], ensure_ascii=False))
    open(dst, "w", encoding="utf-8").write("\n".join(out) + "\n")
    # a name split across two output chunks escapes replace(); check the joined stream too
    if mask and user in "".join(json.loads(l)[2] for l in out[1:] if isinstance(json.loads(l)[2], str)):
        sys.exit("cut: username still present")

if __name__ == "__main__":
    # self-check: a 10 s span plays as 8/8 + 2 = 3 s; time after it shifts by -7 s
    assert remap(5, [(5, 15)]) == 5 and remap(15, [(5, 15)]) == 8 and remap(20, [(5, 15)]) == 13
    main(*sys.argv[1:5])
