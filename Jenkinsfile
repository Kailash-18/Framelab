pipeline {
    agent { label 'framelab-agent' }

    parameters {
        booleanParam(name: 'PUBLISH_ECR', defaultValue: false, description: 'Push the tested main image to ECR')
    }

    environment {
        COMPOSE_PROJECT_NAME = "framelab-ci-${BUILD_NUMBER}"
    }

    options {
        timestamps()
        timeout(time: 45, unit: 'MINUTES')
        disableConcurrentBuilds()
        skipDefaultCheckout(true)
    }

    stages {
        stage('Checkout') {
            steps {
                deleteDir()
                checkout scm
            }
        }

        stage('Python checks') {
            steps {
                sh '''
                    python3 -m venv .venv
                    . .venv/bin/activate
                    python -m pip install --upgrade pip
                    python -m pip install -r requirements-test.txt pip-audit bandit
                    python -m pytest -q
                    python -m tests.security
                    python -m tests.recovery
                    pip-audit -r requirements-test.txt
                    bandit -ll -ii api.py core.py pg_queue.py monitor.py access.py worker.py
                '''
            }
        }

        stage('Prepare ECR images') {
            steps { sh 'bash scripts/ecr.sh prepare' }
        }

        stage('Terraform checks') {
            steps {
                sh '''
                    tar -cf inputs.tar infra registry compose.yaml compose.aws.yaml bootstrap.py edge/nginx.conf
                    docker run --rm --user 1000:1000 --env HOME=/tmp -i --entrypoint /bin/sh "$TF_IMAGE" -ec '
                        cd /tmp
                        tar -xf -
                        for root in registry infra; do
                            terraform -chdir="$root" fmt -check -recursive
                            terraform -chdir="$root" init -backend=false
                            terraform -chdir="$root" validate
                            terraform -chdir="$root" test -no-color
                        done
                    ' < inputs.tar
                '''
            }
        }

        stage('Container smoke') {
            steps {
                sh '''
                    python3 bootstrap.py
                    docker compose -f compose.yaml -f compose.override.yaml -f compose.ci.yaml config --quiet
                    docker compose -f compose.yaml -f compose.override.yaml -f compose.ci.yaml up -d --no-build --pull never --wait --wait-timeout 120
                    for svc in api worker edge postgres; do
                        expected=$(cat artifacts/app.id)
                        if [ "$svc" = edge ]; then expected=$(docker image inspect -f '{{.Id}}' "$EDGE_IMAGE"); fi
                        if [ "$svc" = postgres ]; then expected=$(docker image inspect -f '{{.Id}}' "$POSTGRES_IMAGE"); fi
                        cid=$(docker compose -f compose.yaml -f compose.override.yaml -f compose.ci.yaml ps -q "$svc")
                        test "$(docker inspect -f '{{.Image}}' "$cid")" = "$expected"
                    done
                    .venv/bin/python -m tests.smoke
                '''
            }
            post {
                always {
                    sh '''
                        docker compose -f compose.yaml -f compose.override.yaml -f compose.ci.yaml down --volumes --remove-orphans || true
                        rm -f .env secrets/api_password secrets/worker_password secrets/admin_password
                    '''
                }
            }
        }
        stage('Publish to ECR') {
            when { expression { params.PUBLISH_ECR } }
            steps { sh 'bash scripts/ecr.sh publish' }
        }
    }

    post {
        always {
            archiveArtifacts artifacts: 'artifacts/**', allowEmptyArchive: true, fingerprint: true
            deleteDir()
        }
    }
}
