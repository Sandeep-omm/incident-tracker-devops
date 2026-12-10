pipeline {
    agent { label 'docker-lab' }

    triggers {
        pollSCM('H/2 * * * *')
    }

    environment {
        IMAGE_REPO = 'docker.io/sandy190503/incident-tracker'
    }

    stages {
        stage('Build and test') {
            steps {
                sh 'sh ./mvnw -B clean verify'
            }
            post {
                always {
                    junit 'target/surefire-reports/*.xml'
                }
            }
        }

        stage('Archive JAR') {
            steps {
                archiveArtifacts artifacts: 'target/*.jar', fingerprint: true
            }
        }

        stage('Build Docker image') {
            steps {
                sh '''
                    IMAGE_TAG=$(git rev-parse --short=12 HEAD)
                    docker build -t "$IMAGE_REPO:$IMAGE_TAG" .
                '''
            }
        }

        stage('Publish Docker image') {
            steps {
                withCredentials([usernamePassword(
                    credentialsId: 'docker-hub-push',
                    usernameVariable: 'DOCKERHUB_USER',
                    passwordVariable: 'DOCKERHUB_TOKEN'
                )]) {
                    sh '''
                        set +x
                        DOCKER_CONFIG=$(mktemp -d)
                        export DOCKER_CONFIG
                        trap 'rm -rf -- "$DOCKER_CONFIG"' EXIT

                        IMAGE_TAG=$(git rev-parse --short=12 HEAD)
                        IMAGE="$IMAGE_REPO:$IMAGE_TAG"

                        printf '%s' "$DOCKERHUB_TOKEN" |
                            docker login --username "$DOCKERHUB_USER" --password-stdin
                        docker push "$IMAGE"
                        echo "Published $IMAGE"
                    '''
                }
            }
        }

        stage('Deploy to staging') {
            steps {
                sh '''
                    IMAGE_TAG=$(git rev-parse --short=12 HEAD)
                    sh scripts/deploy-staging.sh "$IMAGE_REPO:$IMAGE_TAG"
                '''
            }
        }
    }
}
