allow_k8s_contexts('k3d-wc')

KUSTOMIZE_FLAGS = [
    '--enable-alpha-plugins',
    '--enable-exec',
    '--load-restrictor',
    'LoadRestrictionsNone',
]

KEDA_APP = 'k8s/base/infrastructure/keda/k8s/base/keda-application.yaml'
OBS_NAMESPACE = 'observability'
OBS_BASE = 'k8s/observability/base'
OBS_LOCAL = 'k8s/overlays/local-dev/observability'
GRAFANA_REPO = 'https://grafana.github.io/helm-charts'
PROMETHEUS_REPO = 'https://prometheus-community.github.io/helm-charts'
OTEL_REPO = 'https://open-telemetry.github.io/opentelemetry-helm-charts'

watch_file(KEDA_APP)
watch_file(OBS_BASE)
watch_file(OBS_LOCAL)

keda_version = read_yaml(KEDA_APP)['spec']['source']['targetRevision']

def helm_template(release, chart, repo, version, namespace, values=[], include_crds=False):
    cmd = [
        'helm', 'template', release, chart,
        '--repo', repo,
        '--version', version,
        '--namespace', namespace,
        '--no-hooks',
    ]
    if include_crds:
        cmd.append('--include-crds')
    for value_file in values:
        cmd.extend(['-f', value_file])
    return local(cmd)

WEB_IGNORE = [
    '**/.git',
    '**/node_modules',
    'dist',
    '.astro',
    '.state',
    '**/*.log',
]

# kustomize() does not track files read by ksops exec generators.
watch_file('k8s/overlays/local-dev/secrets')
watch_file('k8s/base/providers/providers.sops.yaml')
watch_file('k8s/overlays/local-dev/shared/providers-configmap.yaml')
watch_file('.sops.yaml')

docker_build('wc-base', 'base')

docker_build(
    'wc-tools',
    'wc-tools',
    ignore=['**/.git', '**/node_modules'],
)

docker_build(
    'wc-harness',
    '.',
    dockerfile='Dockerfile',
    only=['Dockerfile', 'wc-harness'],
    build_args={
        'BASE_IMAGE': 'wc-base',
        'TOOLS_IMAGE': 'wc-tools',
    },
    ignore=['**/.git', '**/node_modules'],
)

docker_build(
    'wc-db-migrate',
    '.',
    dockerfile='db/Dockerfile',
    only=['db', 'wc-tools/db/changelog/tools.sql'],
    ignore=['**/.git'],
)

docker_build(
    'wc-postgres',
    'base',
    dockerfile_contents='FROM postgres:18\n',
    ignore=['**'],
)

if os.getenv('WC_WEB_DEV', '0') == '1':
    docker_build('wc-web-dev', 'wc-web', target='dev', ignore=WEB_IGNORE)
else:
    docker_build('wc-web', 'wc-web', ignore=WEB_IGNORE)

k8s_yaml(kustomize('k8s/tilt/shared', flags=KUSTOMIZE_FLAGS))
k8s_yaml(kustomize('k8s/tilt/secrets', flags=KUSTOMIZE_FLAGS))
k8s_yaml(kustomize('k8s/tilt/db', flags=KUSTOMIZE_FLAGS))
k8s_yaml(kustomize('k8s/tilt/harness', flags=KUSTOMIZE_FLAGS))

k8s_yaml(helm_template('keda', 'keda', 'https://kedacore.github.io/charts', keda_version, 'keda', include_crds=True))
k8s_yaml(helm_template('loki', 'loki', GRAFANA_REPO, '7.7.0', OBS_NAMESPACE, values=[OBS_BASE + '/loki-values.yaml', OBS_LOCAL + '/loki-values.yaml']))
k8s_yaml(helm_template('tempo', 'tempo', GRAFANA_REPO, '1.24.4', OBS_NAMESPACE, values=[OBS_BASE + '/tempo-values.yaml', OBS_LOCAL + '/tempo-values.yaml']))
k8s_yaml(helm_template('prometheus', 'prometheus', PROMETHEUS_REPO, '31.2.0', OBS_NAMESPACE, values=[OBS_BASE + '/prometheus-values.yaml', OBS_LOCAL + '/prometheus-values.yaml']))
k8s_yaml(helm_template('otel', 'opentelemetry-collector', OTEL_REPO, '0.184.3', OBS_NAMESPACE, values=[OBS_BASE + '/collector-values.yaml', OBS_LOCAL + '/collector-values.yaml']))
k8s_yaml(helm_template('grafana', 'grafana', GRAFANA_REPO, '10.5.15', OBS_NAMESPACE, values=[OBS_BASE + '/grafana-values.yaml', OBS_LOCAL + '/grafana-values.yaml']))
k8s_yaml(kustomize('k8s/observability/dashboards', flags=KUSTOMIZE_FLAGS))

if os.getenv('WC_WEB_DEV', '0') == '1':
    k8s_yaml(kustomize('k8s/tilt/web-dev', flags=KUSTOMIZE_FLAGS))
    k8s_resource('wc-web', resource_deps=['wc-db'], port_forwards=['4321:4321'])
else:
    k8s_yaml(kustomize('k8s/tilt/web', flags=KUSTOMIZE_FLAGS))
    k8s_resource('wc-web', resource_deps=['wc-db'], port_forwards=['4321:4321'])

k8s_resource('wc-harness', resource_deps=['wc-db'])

