"""The shared catalog matches the hardcoded fallback prices on the site."""

from __future__ import annotations

import json
import re
import shutil
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def catalog():
    return json.loads((ROOT / "data" / "services.json").read_text())


def test_pricing_page_rows_match_catalog():
    html = (ROOT / "produk.html").read_text()
    pairs = re.findall(
        r'class="name">([^<]+)</span><span class="dots"></span><span class="amt">\$([0-9]+\.[0-9]{2})</span>',
        html,
    )
    assert pairs
    items = {
        item["name"]: item
        for category in catalog()["categories"]
        for item in category["items"]
    }
    for name, amount in pairs:
        assert name in items, name
        assert f"{items[name]['price']:.2f}" == amount


def test_wash_fold_feature_price_and_note():
    html = (ROOT / "produk.html").read_text()
    assert "$1.00" in html
    assert "10 lb minimum per order" in html
    wash = next(c for c in catalog()["categories"] if c["id"] == "wash-fold")
    assert wash["layout"] == "feature"
    assert wash["from"]["label"] == "Per lb"
    assert wash["from"]["price"] == 1.0
    assert wash["from"]["unit"] == "lb"
    assert wash["items"][0]["price"] == 1.0
    assert wash["items"][0]["unit"] == "lb"
    assert wash["notes"] == "10 lb minimum per order"


def test_home_from_prices_match_catalog():
    html = (ROOT / "index.html").read_text()
    expected = {
        "dry-cleaning": ("From", "6.50"),
        "wash-fold": ("Per lb", "1.00"),
        "laundered-shirts": ("From", "2.00"),
        "tailoring": ("From", "15.00"),
    }
    by_id = {c["id"]: c for c in catalog()["categories"]}
    assert set(expected) == set(by_id)
    for cat_id, (label, amount) in expected.items():
        assert f'data-service="{cat_id}"' in html
        assert by_id[cat_id]["from"]["label"] == label
        assert f"{by_id[cat_id]['from']['price']:.2f}" == amount
        # Fallback HTML still shows the same From price before JS runs.
        card = html.split(f'data-service="{cat_id}"', 1)[1].split("</article>", 1)[0]
        assert f'<span class="from">{label}</span>' in card
        assert f'<span class="price">${amount}</span>' in card


def test_shop_hours_string_stays_and_schedule_is_structured():
    shop = catalog()["shop"]
    assert shop["hours"] == "Mon\u2013Sat \u00b7 7:30 AM \u2013 7:00 PM"
    assert isinstance(shop["hours"], str)
    schedule = shop["schedule"]
    assert schedule["timezone"] == "America/New_York"
    assert schedule["closures"] == []
    by_day = {day["day"]: day for day in schedule["weekly"]}
    assert set(by_day) == {"mon", "tue", "wed", "thu", "fri", "sat", "sun"}
    for day in ("mon", "tue", "wed", "thu", "fri", "sat"):
        assert by_day[day]["open"] == "07:30"
        assert by_day[day]["close"] == "19:00"
    assert by_day["sun"]["closed"] is True
    bundled = json.loads((ROOT / "ios/CrystalClean/Resources/services.json").read_text())
    assert bundled["shop"]["hours"] == shop["hours"]
    assert bundled["shop"]["schedule"] == schedule
    html = (ROOT / "index.html").read_text()
    assert 'data-shop-hours' in html
    assert "Monday – Saturday · 7:30&nbsp;AM – 7:00&nbsp;PM" in html
    assert 'src="hours.js?v=1"' in html
    assert "data.shop.schedule" in (ROOT / "services.js").read_text()
    assert '"opens": "07:30"' in html
    assert '"closes": "19:00"' in html


def test_hours_script_matches_the_open_and_closed_cases():
    node = shutil.which("node")
    if not node:
        return
    script = r"""
const fs = require("fs");
eval(fs.readFileSync("hours.js", "utf8"));
const hours = {
  timezone: "America/New_York",
  weekly: ["mon","tue","wed","thu","fri","sat"].map((day) => ({day, open: "07:30", close: "19:00"})).concat([{day: "sun", closed: true}]),
  closures: [{date: "2025-12-25", name: "Christmas"}]
};
const status = globalThis.CrystalShopHours.status;
function at(iso) { return status(hours, new Date(iso)); }
const open = at("2026-03-02T17:00:00Z");
if (open.badge !== "Open now · closes 7 PM" || !open.isOpen) process.exit(1);
const before = at("2026-03-02T12:00:00Z");
if (before.badge !== "Closed · opens 7:30 AM" || before.isOpen) process.exit(2);
const after = at("2026-03-03T00:00:00Z");
if (after.badge !== "Closed · opens Tue 7:30 AM") process.exit(3);
const sunday = at("2026-03-01T17:00:00Z");
if (sunday.badge !== "Closed · opens Mon 7:30 AM") process.exit(4);
const holiday = at("2025-12-25T17:00:00Z");
if (holiday.isOpen || holiday.badge !== "Closed · opens Fri 7:30 AM") process.exit(5);
if (holiday.closureNotice !== "Closed Thu, Dec 25 for Christmas") process.exit(6);
const later = status(Object.assign({}, hours, {closures: [{date: "2026-03-03", name: "Inventory"}]}), new Date("2026-03-02T17:00:00Z"));
if (!later.isOpen || later.closureNotice !== "Closed Tue, Mar 3 for Inventory") process.exit(7);
"""
    subprocess.run([node, "-e", script], cwd=ROOT, check=True)


def test_pages_load_the_catalog_script():
    for name in ("index.html", "produk.html"):
        html = (ROOT / name).read_text()
        assert 'src="services.js?v=3"' in html
    nginx = (ROOT / "nginx.conf").read_text()
    assert "location = /data/services.json" in nginx
    assert "application/json" in nginx
    assert "max-age=300" in nginx


def test_customer_form_does_not_send_a_test_flag():
    html = (ROOT / "request-pickup.html").read_text()
    assert "is_test" not in html
    assert "X-Test" not in html
    assert "X-App-Key" not in html


def test_nginx_limits_the_webhook_and_echoes_only_site_origins():
    nginx = (ROOT / "nginx.conf").read_text()
    assert "limit_req_zone $binary_remote_addr zone=pickup_webhook:10m rate=10r/m;" in nginx
    assert "limit_req zone=pickup_webhook burst=5 nodelay;" in nginx
    assert "https://crystalcleandrycleaner.com" in nginx
    assert "https://www.crystalcleandrycleaner.com" in nginx
    assert "$http_origin always" not in nginx
    assert "proxy_set_header X-App-Key $http_x_app_key;" in nginx
    assert "proxy_set_header X-Test $http_x_test;" in nginx
    assert "limit_req_zone $binary_remote_addr zone=owners_login:10m rate=5r/m;" in nginx
    assert "location = /owners/login" in nginx
    assert "limit_req zone=owners_login burst=3 nodelay;" in nginx
    assert "location /owners" in nginx
    assert 'X-Robots-Tag "noindex, nofollow"' in nginx
    assert 'Cache-Control "no-store"' in nginx
