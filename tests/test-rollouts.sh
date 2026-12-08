#!/usr/bin/env bash
# Exercise the actual AnalysisTemplate command against successful and failed HTTP responses.
set -euo pipefail
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
helm lint "$root/apps/rollout-canary"
helm template demo-rollout-canary "$root/apps/rollout-canary" --namespace demo-rollout-canary |
  bash "$root/scripts/yaml.sh" json > "$work/rollouts.json"
# Chart overrides must affect both workload and analysis, including namespaced DNS.
helm template custom "$root/apps/rollout-canary" --namespace custom-rollouts \
  --set version=v3 --set analysis.path=missing.html --set image.repository=example.test/demo --set image.tag=v3 |
  bash "$root/scripts/yaml.sh" json |
  jq -e 'all(.[]; .metadata.namespace == "custom-rollouts") and
    any(.[]; .kind == "Rollout" and .metadata.name == "custom" and
      .spec.template.metadata.labels.version == "v3" and .spec.template.metadata.labels.checkpath == "missing.html" and
      .spec.template.spec.containers[0].image == "example.test/demo:v3") and
    any(.[]; .kind == "AnalysisTemplate" and
      .spec.metrics[0].provider.job.spec.template.spec.containers[0].image == "example.test/demo:v3" and
      .spec.metrics[0].provider.job.spec.template.spec.containers[0].args[2] == "custom-canary.custom-rollouts.svc" and
      .spec.metrics[0].provider.job.spec.template.spec.containers[0].args[3] == "{{args.path}}")' >/dev/null
python3 - "$work/rollouts.json" <<'PY'
import http.server
import json
import subprocess
import sys
import threading

with open(sys.argv[1]) as source:
    resources = json.load(source)
rollout = next(r for r in resources if r['kind'] == 'Rollout')
analysis = next(r for r in resources if r['kind'] == 'AnalysisTemplate')
services = {r['metadata']['name']: r for r in resources if r['kind'] == 'Service'}
strategy = rollout['spec']['strategy']['canary']
assert [s['setWeight'] for s in strategy['steps'] if 'setWeight' in s] == [25, 50, 100]
assert strategy['stableService'] in services and strategy['canaryService'] in services
assert all(s['spec']['selector'] == rollout['spec']['selector']['matchLabels'] for s in services.values())
assert strategy['steps'][1] == {'pause': {}}
assert strategy['steps'][4] == {'pause': {'duration': '30s'}}
assert rollout['spec']['progressDeadlineAbort'] is True
assert strategy['maxUnavailable'] == 0
for step in strategy['steps']:
    if 'analysis' in step:
        assert step['analysis']['templates'] == [{'templateName': analysis['metadata']['name']}]
        field = step['analysis']['args'][0]['valueFrom']['fieldRef']['fieldPath'].split('.')
        value = rollout
        for key in field:
            value = value[key]
        assert value == 'index.html'
metric = analysis['spec']['metrics'][0]
assert metric['count'] == 1 and metric['failureLimit'] == 0
job = metric['provider']['job']['spec']
assert job['backoffLimit'] == 0 and job['activeDeadlineSeconds'] <= 60
container = job['template']['spec']['containers'][0]
assert container['image'] == rollout['spec']['template']['spec']['containers'][0]['image']

class Endpoint(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        status = 200 if self.path == '/index.html' else 404
        self.send_response(status)
        self.end_headers()
        self.wfile.write(b'demo page' if status == 200 else b'not found')

    def log_message(self, *args):
        pass

server = http.server.HTTPServer(('127.0.0.1', 0), Endpoint)
thread = threading.Thread(target=server.serve_forever, daemon=True)
thread.start()
try:
    for path, code, status in [('index.html', 0, '200'), ('missing.html', 1, '404')]:
        args = [*container['command'], container['args'][0], '--', '127.0.0.1', path, str(server.server_port)]
        result = subprocess.run(args, capture_output=True, text=True, timeout=15)
        assert result.returncode == code, result.stderr or result.stdout
        assert status in result.stdout, result.stdout
finally:
    server.shutdown()
    server.server_close()
    thread.join()
print('Rollout release gates and HTTP success/failure checks passed.')
PY

helm lint "$root/apps/rollout-bluegreen"
helm template demo-rollout-bluegreen "$root/apps/rollout-bluegreen" --namespace demo-rollout-bluegreen |
  bash "$root/scripts/yaml.sh" json > "$work/bluegreen.json"
python3 - "$work/rollouts.json" "$work/bluegreen.json" <<'PYTEST'
import json
import sys
for path, title, strategy in zip(sys.argv[1:], ['Canary', 'Blue/Green'], ['canary', 'blueGreen']):
    resources = json.load(open(path))
    rollout = next(r for r in resources if r['kind'] == 'Rollout')
    page = next(r for r in resources if r['kind'] == 'ConfigMap')
    assert title + '</h1>' in page['data']['index.html']
    pod = rollout['spec']['template']['spec']
    assert pod['volumes'][0]['configMap']['name'] == page['metadata']['name']
    assert pod['containers'][0]['volumeMounts'][0]['mountPath'] == '/usr/share/nginx/html'
    assert list(rollout['spec']['strategy']) == [strategy]
    if strategy == 'blueGreen':
        config = rollout['spec']['strategy'][strategy]
        services = {r['metadata']['name'] for r in resources if r['kind'] == 'Service'}
        assert services == {config['activeService'], config['previewService']}
        assert config['autoPromotionEnabled'] is False
        analysis = next(r for r in resources if r['kind'] == 'AnalysisTemplate')
        gate = config['prePromotionAnalysis']
        assert gate['templates'] == [{'templateName': analysis['metadata']['name']}]
        assert gate['args'][0]['valueFrom']['fieldRef']['fieldPath'] == 'spec.template.metadata.labels.checkpath'
        job = analysis['spec']['metrics'][0]['provider']['job']['spec']['template']['spec']['containers'][0]
        assert job['args'][2] == config['previewService'] + '.' + rollout['metadata']['namespace'] + '.svc'
print('Both strategy pages and blue/green promotion gates passed.')
PYTEST
