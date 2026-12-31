# PostgreSQL

Local Compose automatically merges compose.override.yaml. The PostgreSQL 16 container initializes a new volume from schema.sql and local.sql. Run python -m app.bootstrap before the first startup. Keep the generated secrets with the volume. Changing a file alone does not rotate database passwords.

The API serializes reservations per owner. Workers claim jobs with row locks and skip locked rows. They commit successful completion and a unique charge together. Only the current unexpired attempt can complete. Each worker reports its container hostname. Set EXPECTED_WORKERS on the API when scaling replicas. SLOTS sets concurrency inside each worker.

The metrics function runs as a non-login role with SELECT on the state column and a dedicated policy under forced row security. Application connections set the authenticated owner within a transaction. Do not expose the API database login to users.

## AWS initialization

Before launch create /<project>/app/env as a SecureString with the default SSM key. Store a JSON object with SIGNING_KEY, LUNA_PASSWORD, RIVER_PASSWORD and OPS_PASSWORD. Generate four distinct 64-character lowercase hexadecimal secrets. Use the same parameter for all hosts. Rotate through a coordinated refresh. Keep secrets outside Git and Terraform.

1. Before provisioning, create two SecureString parameters under /<project>/db/api and /<project>/db/worker with distinct generated passwords using the default SSM key. Include the trusted RDS certificate bundle at /etc/framelab/rds-ca.pem and PostgreSQL 16 client tools in the app AMI.
2. Terraform creates a private instance with a managed administrator secret. Boot waits for both role connections for 120 attempts, ten seconds apart. If this times out, use step 4. From one app host via the approved bastion, use the RDS endpoint and administrator secret from Secrets Manager. Enter the password interactively. Copy schema.sql to the host for this step.

    PGSSLMODE=verify-full PGSSLROOTCERT=/etc/framelab/rds-ca.pem psql -h <endpoint> -U framelab_admin -d framelab -W -v ON_ERROR_STOP=1 -f schema.sql

3. In a separate authenticated psql session, run the two commands below and enter the respective SSM passwords interactively. Never apply local.sql on AWS.

    \password framelab_api
    \password framelab_worker

4. If startup timed out, finish migration and replace timed-out hosts through the group so boot also installs the optional metric timer. For a manual Compose restart on an initialized host use /opt/framelab as root. The admin password stays outside the application.

    docker compose --env-file .env --env-file deployment.env -f compose.yaml -f compose.aws.yaml up -d --no-build --pull never --wait

Use schema.sql once on an empty database. Review migrations separately for an existing installation. No old data is imported. The direct Python lab still uses its own SQLite file.
