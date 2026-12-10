pipeline {
    agent any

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
    }
}
