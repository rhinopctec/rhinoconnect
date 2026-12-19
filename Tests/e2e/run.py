"""End-to-end test of the deployment stack.

Starts deploy/compose.yaml, or docker-compose.yml when called with "simple", registers the first admin, sets up the authenticator,
connects a real Linux agent, and checks that an impostor with the same device ID is refused.
Requires Docker, playwright (chromium) and pyotp.  Screenshots go to ./e2e-results.
"""
import json
import os
import pathlib
import re
import secrets
import shutil
import sqlite3
import subprocess
import sys
import time
import uuid
import zipfile

import pyotp
from playwright.sync_api import Error as PlaywrightError, sync_playwright

ROOT = pathlib.Path(__file__).resolve().parents[2]
SIMPLE = sys.argv[1:] == ["simple"]
DEPLOY = ROOT if SIMPLE else ROOT / "deploy"
RESULTS = ROOT / "e2e-results" / ("simple" if SIMPLE else "full")
# The simple stack is tested through the machine's address: browsers give "localhost" special treatment over http.
BASE = "http://" + subprocess.check_output(["hostname", "-I"], text=True).split()[0] + ":5000" if SIMPLE else "https://localhost"
BRAND = (ROOT / "branding" / "Brand.props").read_text(encoding="utf-8")


def brand(prop):
    return re.search(rf"<{prop}>(.*?)</{prop}>", BRAND).group(1)


NAME, SLUG = brand("BrandName"), brand("BrandSlug")


def run(*args, **kwargs):
    print("$", *args[:6], flush=True)
    return subprocess.run(args, check=True, text=True, capture_output=True, **kwargs).stdout


def compose(*args):
    return run("docker", "compose", *args, cwd=DEPLOY)


def sql(query):
    if SIMPLE:
        copy = ROOT / "e2e-work" / "AppData"
        shutil.rmtree(copy, ignore_errors=True)
        compose("cp", "server:/app/AppData", str(copy))
        with sqlite3.connect(copy / "server.db") as db:
            row = db.execute(query).fetchone()
            return str(row[0]) if row else ""
    return compose("exec", "-T", "db", "psql", "-U", "remote", "-d", "remote", "-tAc", query).strip()


def wait_for(description, check, timeout=90):
    end = time.time() + timeout
    while time.time() < end:
        if check():
            print("PASS", description, flush=True)
            return
        time.sleep(2)
    raise AssertionError(f"Timed out: {description}")


def expect(description, condition):
    if not condition:
        raise AssertionError(description)
    print("PASS", description, flush=True)


NETWORK = "rhinoconnect_default" if SIMPLE else "remote_web"


def start_agent(name, folder, device_id, org_id, network):
    (folder / "ConnectionInfo.json").write_text(json.dumps(
        {"DeviceID": device_id, "Host": BASE if SIMPLE else "http://server:5000", "OrganizationID": org_id}))
    run("docker", "run", "-d", "--name", name, "--hostname", name, "--network", network,
        "-v", f"{folder}:/agent", "-w", "/agent",
        "mcr.microsoft.com/dotnet/runtime-deps:10.0", f"/agent/{SLUG}_Agent")


def open_page(page, url):
    # Chromium aborts loads while Docker is still adding network interfaces to the host.
    for attempt in range(5):
        try:
            return page.goto(url)
        except PlaywrightError as error:
            if "ERR_NETWORK_CHANGED" not in str(error) or attempt == 4:
                raise
            time.sleep(3)


def browser_steps(page, download_to):
    open_page(page, f"{BASE}/Account/Register")
    email, password = "admin@example.com", "Aa1" + secrets.token_hex(12)
    page.locator("input[name='Input.Email']").fill(email)
    page.locator("input[name='Input.Password']").fill(password)
    page.locator("input[name='Input.ConfirmPassword']").fill(password)
    page.screenshot(path=RESULTS / "1-register.png")
    page.get_by_role("button", name="Register").click()

    open_page(page, BASE)
    page.get_by_text("Two-Factor Authentication Required").wait_for()
    expect("site title is the brand name", NAME in page.title())
    page.screenshot(path=RESULTS / "2-authenticator-required.png")

    response = page.request.get(f"{BASE}/api/devices")
    expect("API refuses a session without 2FA", response.status in (401, 403))
    response = page.request.get(f"{BASE}/Viewer", max_redirects=0)
    expect("remote control viewer refuses a session without 2FA", response.status == 302)

    open_page(page, f"{BASE}/Account/Manage/EnableAuthenticator")
    key = page.locator("kbd").inner_text().replace(" ", "").upper()
    page.locator("input[name='Input.Code']").fill(pyotp.TOTP(key).now())
    page.get_by_role("button", name="Verify").click()
    page.get_by_text("recovery codes").first.wait_for()

    open_page(page, BASE)
    page.get_by_text("Two-Factor Authentication Required").wait_for(state="hidden")
    page.wait_for_timeout(3000)
    page.screenshot(path=RESULTS / "3-home.png")
    response = page.request.get(f"{BASE}/api/devices")
    expect("API accepts a session with 2FA", response.ok)

    open_page(page, f"{BASE}/Viewer")
    page.wait_for_timeout(2000)
    page.locator("img[alt='" + NAME + "']").wait_for()
    page.screenshot(path=RESULTS / "5-viewer.png")
    open_page(page, BASE)

    for path in (f"Win-x64/{SLUG}_Desktop.exe", f"Win-x86/{SLUG}_Desktop.exe", f"Linux-x64/{SLUG}_Desktop",
                 f"{SLUG}-Win-x64.zip", f"{SLUG}-Win-x86.zip", f"{SLUG}-MacOS-x64.zip", f"{SLUG}-MacOS-arm64.zip"):
        head = page.request.head(f"{BASE}/Content/{path}")
        expect(f"{path} is served", head.ok and int(head.headers["content-length"]) > 1_000_000)
    installer = page.request.get(f"{BASE}/api/ClientDownloads/WindowsInstaller/test-org").text()
    expect("Windows installer is branded", "__BRAND" not in installer and f"{SLUG}_Service" in installer)
    expect("Windows installer uses the address it was downloaded from", f'"{BASE}"' in installer)

    zip_response = page.request.get(f"{BASE}/Content/{SLUG}-Linux.zip", timeout=120_000)
    download_to.write_bytes(zip_response.body())


def device_row(device_id):
    return sql(f"""select "DeviceName" || '|' || case when "IsOnline" then 'true' else 'false' end || '|' || coalesce(length("SecretHash"), 0)
                   from "Devices" where "ID" = '{device_id}'""")


def main():
    RESULTS.mkdir(parents=True, exist_ok=True)
    work = ROOT / "e2e-work" / RESULTS.name
    work.mkdir(parents=True, exist_ok=True)
    if not SIMPLE:
        (DEPLOY / "backups").mkdir(exist_ok=True)
    os.environ["DOMAIN"] = "localhost"
    os.environ["POSTGRES_PASSWORD"] = secrets.token_hex(16)
    ok = False
    try:
        compose("up", "-d", "--no-build", "--wait", "--wait-timeout", "180")
        print("PASS stack is healthy", flush=True)

        with sync_playwright() as p:
            browser = p.chromium.launch()
            context = browser.new_context(ignore_https_errors=True, viewport={"width": 1280, "height": 800})
            page = context.new_page()
            try:
                browser_steps(page, work / "agent.zip")
            except BaseException:
                page.screenshot(path=RESULTS / "failure.png")
                (RESULTS / "failure.html").write_text(page.content(), encoding="utf-8")
                raise

            org_id = sql('select "ID" from "Organizations"')
            device_id = str(uuid.uuid4())
            for folder in ("genuine", "impostor"):
                with zipfile.ZipFile(work / "agent.zip") as z:
                    z.extractall(work / folder)
                (work / folder / f"{SLUG}_Agent").chmod(0o755)

            start_agent("genuine", work / "genuine", device_id, org_id, NETWORK)
            wait_for("agent enrolls", lambda: device_row(device_id) == "genuine|true|64")
            mode = run("stat", "-c", "%a", str(work / "genuine" / "ConnectionInfo.json")).strip()
            expect("agent credentials are readable only by root", mode == "600")

            start_agent("impostor", work / "impostor", device_id, org_id, NETWORK)
            wait_for("impostor is refused", lambda: "Device secret is incorrect" in compose("logs", "server"))
            expect("genuine device is unchanged", device_row(device_id) == "genuine|true|64")
            run("docker", "rm", "-f", "impostor")

            page.reload()
            page.get_by_text("genuine").first.wait_for()
            page.wait_for_timeout(3000)
            page.screenshot(path=RESULTS / "4-device-online.png")

            run("docker", "stop", "genuine")
            wait_for("stopped agent shows offline", lambda: device_row(device_id) == "genuine|false|64")
            run("docker", "start", "genuine")
            wait_for("agent reconnects with its saved secret", lambda: device_row(device_id) == "genuine|true|64")
            browser.close()

        if not SIMPLE:
            wait_for("database backup is written", lambda: "Saved /backups/" in compose("logs", "backup"))
        ok = True
    finally:
        with open(RESULTS / "logs.txt", "w", encoding="utf-8") as f:
            for command in (["docker", "compose", "logs", "--no-color"], ["docker", "logs", "genuine"], ["docker", "logs", "impostor"]):
                f.write(f"\n===== {' '.join(command)}\n")
                f.flush()
                subprocess.run(command, cwd=DEPLOY, stdout=f, stderr=subprocess.STDOUT)
        subprocess.run(["docker", "rm", "-f", "genuine", "impostor"], capture_output=True)
        subprocess.run(["docker", "compose", "down", "-v"], cwd=DEPLOY, capture_output=True)
        if not ok:
            print((RESULTS / "logs.txt").read_text(encoding="utf-8")[-12000:])


if __name__ == "__main__":
    try:
        main()
    except subprocess.CalledProcessError as error:
        print(error.stdout, error.stderr)
        sys.exit(1)
