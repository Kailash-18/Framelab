"""Browser acceptance test. No credentials, personal profiles or external sites in evidence."""

import json
import os
from urllib.parse import urlsplit
from pathlib import Path

from playwright.sync_api import expect, sync_playwright

from tests.lab import lab

out = Path("artifacts/browser")
out.mkdir(exist_ok=True, parents=True)
with lab() as (base, env, worker, spawn), sync_playwright() as p:
    browser = p.chromium.launch(
        channel=os.getenv("BROWSER_CHANNEL", "chrome") or None, timeout=30000
    )

    traffic = set()

    def observe(response):
        parsed = urlsplit(response.url)
        path = parsed.path
        if path.startswith("/api/jobs/"):
            path = "/api/jobs/{id}"
        traffic.add((response.url.startswith(base + "/"), response.request.method, path, response.status))

    def sign_in(name):
        page = browser.new_page(viewport={"width": 1360, "height": 880})
        page.on('response', observe)
        page.goto(base)
        page.select_option("#name", name)
        page.fill("#password", env[name.upper() + "_PASSWORD"])
        page.click("#login button")
        page.wait_for_selector("#exit", timeout=8000)
        return page

    user = sign_in("luna")
    ops = sign_in("ops")
    user.click("#generate")
    expect(user.locator("#job")).to_contain_text("running", timeout=12000)
    expect(ops.locator("#metrics")).to_contain_text("Online", timeout=8000)
    expect(ops.locator("#metrics article").nth(5)).to_contain_text("1", timeout=8000)
    ops.screenshot(path=str(out / "live.png"), full_page=True)
    expect(user.locator("#job")).to_contain_text("done", timeout=45000)
    expect(user.locator("#credits article").last).to_contain_text("1", timeout=5000)
    user.screenshot(path=str(out / "completed.png"), full_page=True)
    worker.terminate()
    worker.wait()
    expect(ops.locator("#alerts")).to_contain_text("Worker offline", timeout=24000)
    ops.screenshot(path=str(out / "alert.png"), full_page=True)
    spawn("-m", "app.worker")
    expect(ops.locator("#metrics")).to_contain_text("Online", timeout=12000)
    print(
        "PASS browser login -> running -> done -> charge -> worker offline -> recovered"
    )
    assert all(row[0] for row in traffic)
    (out / "network.json").write_text(json.dumps([
        {"method": method, "path": path, "status": code}
        for _, method, path, code in sorted(traffic)
    ], indent=2))
    browser.close()

