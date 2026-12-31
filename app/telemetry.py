"""Private notification sink, independent of the API and database."""
import json
import secrets
from pathlib import Path

from fastapi import FastAPI, HTTPException, Request

SECRET_DIR = Path("/run/secrets")
receiver = FastAPI(docs_url=None, redoc_url=None, openapi_url=None)


def service_token(request: Request, name: str) -> bool:
    try:
        token = (SECRET_DIR / name).read_bytes().strip()
    except FileNotFoundError:
        return False
    supplied = request.headers.get("authorization", "").encode()
    return len(token) == 64 and secrets.compare_digest(supplied, b"Bearer " + token)


@receiver.post("/alerts")
async def notify(request: Request):
    if not service_token(request, "alert_token"):
        raise HTTPException(401)
    payload = await request.json()
    for alert in payload["alerts"]:
        print(json.dumps({
            "event": "notification",
            "name": alert["labels"]["alertname"],
            "status": alert["status"],
            "action": alert["annotations"].get("summary"),
        }), flush=True)
    return {"accepted": len(payload["alerts"])}
