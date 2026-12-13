pipeline {
    agent any

    environment {
        IMAGE_NAME = 'ghcr.io/polinapolupan/threat-service'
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
                    sh '''
                        ssh -i "$SSH_KEY" \
                            "$SSH_USER@192.168.1.5" \
                            "cd ~/threat-service-deploy && \
                             grep '^IMAGE_TAG=' .env > .previous_image"
                    '''

                    script {
                        writeFile file: '.deploy_started', text: 'true'
                    }

                    sh '''
                        ssh -i "$SSH_KEY" \
                            "$SSH_USER@192.168.1.5" \
                            "cd ~/threat-service-deploy && \
                             sed -i 's/^IMAGE_TAG=.*/IMAGE_TAG=${GIT_COMMIT}/' .env && \
                             docker compose --env-file .env -f docker-compose.deploy.yml pull app && \
                             docker compose --env-file .env -f docker-compose.deploy.yml up -d"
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
                        ssh -i "$SSH_KEY" \
                            "$SSH_USER@192.168.1.5" \
                            'i=0
                             while [ "$i" -lt 30 ]; do
                                 curl -fsS http://localhost:8080/health && {
                                     echo "Health check passed"
                                     exit 0
                                 }
                                 i=$((i + 1))
                                 sleep 2
                             done
                             echo "Health check failed"
                             exit 1'
                    '''
                }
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
                        -JBASE_URL=http://192.168.1.5:8080 \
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
                    echo 'Deployment failed. Rolling back...'

                    withCredentials([
                        sshUserPrivateKey(
                            credentialsId: 'deploy-ssh-key',
                            keyFileVariable: 'SSH_KEY',
                            usernameVariable: 'SSH_USER'
                        )
                    ]) {
                        sh '''
                            ssh -i "$SSH_KEY" \
                                "$SSH_USER@192.168.1.5" \
                                'set -e
                                 cd ~/threat-service-deploy
                                 test -s .previous_image
                                 grep -v "^IMAGE_TAG=" .env > .env.tmp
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
                    echo 'Deployment did not start. Rollback is not required.'
                }
            }
        }
    }
}
