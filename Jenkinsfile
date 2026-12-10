pipeline {
    agent { label 'docker-lab' }

    triggers {
        pollSCM('H/2 * * * *')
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
                    docker version
                    IMAGE_TAG=$(git rev-parse --short=12 HEAD)
                    docker build -t "incident-tracker:$IMAGE_TAG" .
                '''
            }
        }
    }
}
