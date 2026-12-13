
pipeline {
    agent any

    environment {
        IMAGE_NAME = 'ghcr.io/polinapolupan/threat-service'
        DEPLOY_HOST = '192.168.1.6'
        DEPLOY_DIR = '~/threat-service-deploy'
        SSH_OPTIONS = '-o BatchMode=yes -o StrictHostKeyChecking=yes -o UserKnownHostsFile=/var/jenkins_home/.ssh/known_hosts'
    }

    stages {
        stage('Lint and Test') {
            steps {
                sh '''
                    docker run --rm \
                        -v jenkins_jenkins_home:/jenkins_home \
                        -w /jenkins_home/workspace/threat-service-pipeline \
                        golang:1.27.2 \
                        sh -c '
                            set -e
                            test -z "$(gofmt -l .)"
                            go vet ./...
                            go test -race ./...
                        '
                '''
            }
        }

        stage('Build') {
            steps {
                sh '''
                    docker build \
                        -t ${IMAGE_NAME}:${GIT_COMMIT} \
                        .
                '''
            }
        }

        stage('Security Scan') {
            steps {
                sh '''
                    docker run --rm \
                        -v /var/run/docker.sock:/var/run/docker.sock \
                        -v trivy_cache:/root/.cache/ \
                        aquasec/trivy:0.58.2 \
                        image \
                        --scanners vuln \
                        --severity CRITICAL \
                        --exit-code 1 \
                        ${IMAGE_NAME}:${GIT_COMMIT}
                '''
            }
        }

        stage('Publish') {
            steps {
                withCredentials([
                    usernamePassword(
                        credentialsId: 'ghcr-credentials',
                        usernameVariable: 'GHCR_USER',
                        passwordVariable: 'GHCR_TOKEN'
                    )
                ]) {
                    sh '''
                        set +x
                        echo "$GHCR_TOKEN" | docker login ghcr.io \
                            -u "$GHCR_USER" --password-stdin

                        docker push ${IMAGE_NAME}:${GIT_COMMIT}

                        docker logout ghcr.io
                    '''
                }
            }
        }

        stage('Deploy') {
            steps {
                sh 'rm -f .deploy_started'

                withCredentials([
                    sshUserPrivateKey(
                        credentialsId: 'deploy-ssh-key',
                        keyFileVariable: 'SSH_KEY',
                        usernameVariable: 'SSH_USER'
                    )
                ]) {
                    // Save the currently deployed image tag.
                    sh '''
                        ssh $SSH_OPTIONS \
                            -i "$SSH_KEY" \
                            "$SSH_USER@$DEPLOY_HOST" \
                            "cd $DEPLOY_DIR && grep '^IMAGE_TAG=' .env > .previous_image && test -s .previous_image"
                    '''

                    // From this point, a failed deployment requires rollback.
                    sh 'touch .deploy_started'

                    // Update the image tag and deploy.
                    sh '''
                        ssh $SSH_OPTIONS \
                            -i "$SSH_KEY" \
                            "$SSH_USER@$DEPLOY_HOST" \
                            "bash -s -- '$GIT_COMMIT'" <<'REMOTE'
set -e

cd ~/threat-service-deploy

NEW_TAG="$1"

awk '!/^IMAGE_TAG=/' .env > .env.tmp
printf 'IMAGE_TAG=%s\\n' "$NEW_TAG" >> .env.tmp
mv .env.tmp .env

docker compose --env-file .env -f docker-compose.deploy.yml pull app
docker compose --env-file .env -f docker-compose.deploy.yml up -d

REMOTE
                    '''
                }
            }
        }

        stage('Health Check') {
            steps {
                withCredentials([
                    sshUserPrivateKey(
                        credentialsId: 'deploy-ssh-key',
                        keyFileVariable: 'SSH_KEY',
                        usernameVariable: 'SSH_USER'
                    )
                ]) {
                    sh '''
                        ssh $SSH_OPTIONS \
                            -i "$SSH_KEY" \
                            "$SSH_USER@$DEPLOY_HOST" \
                            'i=0
                             while [ "$i" -lt 30 ]; do
                                 if curl -fsS http://localhost:8080/health; then
                                     echo "Health check passed"
                                     exit 0
                                 fi

                                 i=$((i + 1))
                                 sleep 2
                             done

                             echo "Health check failed"
                             exit 1'
                    '''
                }

                // Deployment is healthy; don't roll it back for later test failures.
                sh 'rm -f .deploy_started'
            }
        }

        stage('Performance Test') {
            steps {
                sh '''
                    rm -rf performance/results
                    mkdir -p performance/results

                    docker run --rm \
                        -v jenkins_jenkins_home:/jenkins_home \
                        -w /jenkins_home/workspace/threat-service-pipeline \
                        alpine/jmeter:5.6.3 \
                        -n \
                        -t performance/threat-service.jmx \
                        -JBASE_URL=http://192.168.1.6:8080 \
                        -l performance/results/results.jtl \
                        -e \
                        -o performance/results/report

                    docker run --rm \
                        -v jenkins_jenkins_home:/jenkins_home \
                        -w /jenkins_home/workspace/threat-service-pipeline \
                        python:3.13-alpine \
                        python performance/scripts/check_results.py \
                        performance/results/results.jtl
                '''
            }

            post {
                always {
                    archiveArtifacts(
                        artifacts: 'performance/results/**',
                        allowEmptyArchive: true,
                        fingerprint: true
                    )
                }
            }
        }
    }

    post {
        failure {
            script {
                if (fileExists('.deploy_started')) {
                    echo 'Deployment or health check failed. Rolling back...'

                    withCredentials([
                        sshUserPrivateKey(
                            credentialsId: 'deploy-ssh-key',
                            keyFileVariable: 'SSH_KEY',
                            usernameVariable: 'SSH_USER'
                        )
                    ]) {
                        sh '''
                            ssh $SSH_OPTIONS \
                                -i "$SSH_KEY" \
                                "$SSH_USER@$DEPLOY_HOST" \
                                'set -e

                                 cd ~/threat-service-deploy

                                 test -s .previous_image

                                 awk "!/^IMAGE_TAG=/" .env > .env.tmp
                                 cat .previous_image >> .env.tmp
                                 mv .env.tmp .env

                                 docker compose --env-file .env -f docker-compose.deploy.yml pull app
                                 docker compose --env-file .env -f docker-compose.deploy.yml up -d

                                 i=0
                                 while [ "$i" -lt 30 ]; do
                                     if curl -fsS http://localhost:8080/health; then
                                         echo "Rollback health check passed"
                                         exit 0
                                     fi

                                     i=$((i + 1))
                                     sleep 2
                                 done

                                 echo "Rollback health check failed"
                                 exit 1'
                        '''
                    }
                } else {
                    echo 'Deployment did not start or deployment already passed health check. Rollback is not required.'
                }
            }
        }
    }
}
