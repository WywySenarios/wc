pipeline {
  agent { label 'generic' }

  options {
    disableConcurrentBuilds()
    buildDiscarder(logRotator(numToKeepStr: '30'))
  }

  stages {
    stage('schema') {
      steps {
        withChecks('schema') {
          sh 'make schema'
        }
      }
    }
  }

  post {
    always {
      cleanWs()
    }
  }
}
