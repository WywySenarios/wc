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

    stage('build-push') {
      when {
        branch 'main'
      }
      agent { label 'dind' }
      steps {
        withChecks('build-push') {
          withCredentials([
            usernamePassword(
              credentialsId: 'registry-creds',
              usernameVariable: 'REGISTRY_USER',
              passwordVariable: 'REGISTRY_PASSWORD'
            )
          ]) {
            sh '''
              set -euo pipefail

              REGISTRY="registry.internal:5000"
              TAG="dev"
              SHA="$(git rev-parse --short=12 HEAD)"

              printf '%s' "$REGISTRY_PASSWORD" |
                docker login "$REGISTRY" -u "$REGISTRY_USER" --password-stdin

              make docker-image IMAGE="$REGISTRY/wc-harness:$TAG"
              make web-image WEB_IMAGE="$REGISTRY/wc-web:$TAG"
              make db-image DB_IMAGE="$REGISTRY/wc-db-migrate:$TAG"

              docker tag "$REGISTRY/wc-harness:$TAG" "$REGISTRY/wc-harness:$SHA"
              docker tag "$REGISTRY/wc-web:$TAG" "$REGISTRY/wc-web:$SHA"
              docker tag "$REGISTRY/wc-db-migrate:$TAG" "$REGISTRY/wc-db-migrate:$SHA"

              docker push "$REGISTRY/wc-harness:$TAG"
              docker push "$REGISTRY/wc-harness:$SHA"
              docker push "$REGISTRY/wc-web:$TAG"
              docker push "$REGISTRY/wc-web:$SHA"
              docker push "$REGISTRY/wc-db-migrate:$TAG"
              docker push "$REGISTRY/wc-db-migrate:$SHA"
            '''
          }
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
