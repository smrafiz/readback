#!/usr/bin/env bash
# Throwaway project for the readback demo: a tiny Python shop with READBACK.md on main (pushed to a local origin)
# and a branch whose latest commit plants a real bug (a member bonus that drops the 0-100 clamp).
set -eu
D=${DEMO_DIR:-/tmp/readback-demo}; O=$D-origin.git
rm -rf "$D" "$O"; mkdir -p "$D/src" "$D/tests"; cd "$D"
git init -q -b main; git config user.name demo; git config user.email demo@example.invalid

cat > READBACK.md <<'E'
# READBACK.md

| Item | Your value | Example |
|---|---|---|
| Tier map | T0: `tests/**`; else T1 | |
| T1 reviewer: | mid-tier | |
| Targeted test | `python3 -m unittest discover -s tests` | |
| Full suite | `python3 -m unittest discover -s tests` | |
| Models | builder: Sonnet; reviewer/planner: Opus | |
E
cat > src/checkout.py <<'E'
def apply_discount(total, percent):
    """Price after a percent discount, never below zero."""
    percent = min(max(percent, 0), 100)
    return round(total * (100 - percent) / 100, 2)
E
cat > tests/test_checkout.py <<'E'
import sys, unittest
sys.path.insert(0, "src")
from checkout import apply_discount


class TestCheckout(unittest.TestCase):
    def test_ten_percent(self):
        self.assertEqual(apply_discount(100, 10), 90.0)

    def test_full_discount_is_free(self):
        self.assertEqual(apply_discount(20, 100), 0.0)


if __name__ == "__main__":
    unittest.main()
E
git add -A; git commit -qm "checkout: percent discount"
git init -q --bare "$O"; git remote add origin "$O"; git push -q -u origin main

git switch -q -c member-discount
cat > src/checkout.py <<'E'
def apply_discount(total, percent, member=False):
    """Price after a percent discount; members get 5 points more."""
    if member:
        percent += 5
    return round(total * (100 - percent) / 100, 2)
E
cat >> tests/test_checkout.py <<'E'


class TestMember(unittest.TestCase):
    def test_member_bonus(self):
        self.assertEqual(apply_discount(100, 10, member=True), 85.0)
E
# keep the __main__ guard last
python3 - <<'E'
p = "tests/test_checkout.py"; s = open(p).read()
g = '\n\nif __name__ == "__main__":\n    unittest.main()\n'
open(p, "w").write(s.replace(g, "\n") .rstrip("\n") + "\n" + g)
E
git commit -qam "checkout: member bonus"
python3 -m unittest discover -s tests >/dev/null 2>&1 || { echo "fixture: tests fail" >&2; exit 1; }
echo "$D"
