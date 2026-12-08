#!/usr/bin/env python3
"""Publish only catalog.json to the tax-data branch; preserve history and avoid main commits."""
import base64
import json
import os
from pathlib import Path
import subprocess
import sys

repo = os.environ['GITHUB_REPOSITORY']
path = Path(sys.argv[1])
def gh(*args):
    return subprocess.run(['gh', *args], check=True, capture_output=True, text=True).stdout
# The workflow has already decoded and tested this exact artifact.
branch = subprocess.run(['gh','api',f'repos/{repo}/git/ref/heads/tax-data'],capture_output=True,text=True)
if branch.returncode:
    default_sha = gh('api',f'repos/{repo}/git/ref/heads/main','--jq','.object.sha').strip()
    gh('api',f'repos/{repo}/git/refs','-f','ref=refs/heads/tax-data','-f',f'sha={default_sha}')
existing = subprocess.run(['gh','api',f'repos/{repo}/contents/catalog.json?ref=tax-data'],capture_output=True,text=True)
body = {'message':'Refresh official tax tables', 'branch':'tax-data', 'content':base64.b64encode(path.read_bytes()).decode()}
if existing.returncode == 0:
    body['sha'] = json.loads(existing.stdout)['sha']
request = path.with_suffix('.request.json');request.write_text(json.dumps(body))
try:
    gh('api','--method','PUT',f'repos/{repo}/contents/catalog.json','--input',str(request))
finally:
    request.unlink()
