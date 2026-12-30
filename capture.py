"""Browser acceptance test. No credentials, personal profiles or external sites in evidence."""

import os
from pathlib import Path

from playwright.sync_api import expect, sync_playwright

from lab import lab

out = Path("evidence")
out.mkdir(exist_ok=True)
with lab() as (base, env, worker, spawn), sync_playwright() as p:
    browser = p.chromium.launch(
        channel=os.getenv("BROWSER_CHANNEL", "chrome") or None, timeout=30000
    )

    def sign_in(name):
        page = browser.new_page(viewport={"width": 1360, "height": 880})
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
    spawn("worker.py")
    expect(ops.locator("#metrics")).to_contain_text("Online", timeout=12000)
    print(
        "PASS browser login -> running -> done -> charge -> worker offline -> recovered"
    )
    browser.close()
