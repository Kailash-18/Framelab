"""Generate a local-only environment once, never print credentials in CI."""
from secrets import token_hex
import os
with os.fdopen(os.open(".env",os.O_CREAT|os.O_WRONLY|os.O_EXCL,0o600),"w") as f:
    for key in ("SIGNING_KEY","DEMO_PASSWORD","OPS_PASSWORD"):
        print(key+"="+token_hex(32),file=f)
print("Created .env. Keep it private.")
