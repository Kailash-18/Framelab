\set api_password `cat /run/secrets/api_password`
\set worker_password `cat /run/secrets/worker_password`
ALTER ROLE framelab_api PASSWORD :'api_password';
ALTER ROLE framelab_worker PASSWORD :'worker_password';
