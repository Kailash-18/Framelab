"""Generate a local-only environment once, never print credentials in CI."""

import os
from secrets import token_hex

with os.fdopen(os.open(".env", os.O_CREAT | os.O_WRONLY | os.O_EXCL, 0o600), "w") as f:
    for key in ("SIGNING_KEY", "LUNA_PASSWORD", "RIVER_PASSWORD", "OPS_PASSWORD"):
        print(key + "=" + token_hex(32), file=f)
print("Created .env. Keep it private.")
