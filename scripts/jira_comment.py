#!/usr/bin/env python3
"""
Post a rich (ADF) JIRA comment for a Salesforce PR validation or deployment result.

This is wired into the GitHub Actions pipelines in .github/workflows:
  * deploy.yml                         -> COMMENT_TYPE=deploy (post-merge deployment to dev/qa/intuat)
  * deploy-dev.yml / deploy-qa.yml /   -> COMMENT_TYPE=pr     (pull-request validation / quality gates)
    deploy-intuat.yml

The comment is posted to every JIRA ticket that can be resolved from the
change (branch name, PR title and commit messages), so a single deployment
that carries several tickets updates all of them.

Ticket resolution (in priority order):
  1. JIRA_KEYS / JIRA_KEY  : explicit, space/comma separated keys (e.g. "GDP-12 GDP-15")
  2. Derived from JIRA_SOURCES text using the JIRA_PROJECT_KEY regex.
     JIRA_SOURCES is any free text (branch names, PR title, commit messages...).

Required env vars (all cases):
  COMMENT_TYPE     : "pr" | "deploy"                          (default: deploy)
  JOB_STATUS       : "success" | "failure" | "cancelled"
  TARGET_BRANCH    : target / environment branch name (dev | qa | intuat | ...)
  ACTOR            : GitHub actor
  RUN_URL          : link to the GitHub Actions run
  JIRA_BASE_URL    : e.g. https://salesforce.atlassian.net
  JIRA_USER_EMAIL  : Atlassian account email
  JIRA_API_TOKEN   : Atlassian API token
  CHANGED_FILES    : output of `git diff --name-status` (may be empty)

Ticket resolution env vars (provide at least one):
  JIRA_KEYS / JIRA_KEY : explicit keys, space/comma separated
  JIRA_SOURCES         : free text scanned for <PROJECT>-<number>
  JIRA_PROJECT_KEY     : project key used for auto-detection (default: GDP)

Additional for COMMENT_TYPE=pr:
  PR_TITLE, PR_URL, HEAD_BRANCH

Additional for COMMENT_TYPE=deploy:
  DEPLOY_SHA, COMMIT_MSG, PR_TITLE (optional), PR_URL (optional)

Exit codes:
  0  success, or nothing to do (no keys / no credentials)
  1  every attempted post failed
"""
import base64
import json
import os
import re
import sys
import urllib.error
import urllib.request

CHANGE_MAP = {'A': 'Added', 'M': 'Modified', 'D': 'Deleted', 'R': 'Renamed', 'C': 'Copied'}
TYPE_MAP = {
    'classes': 'Apex Class', 'triggers': 'Apex Trigger', 'lwc': 'LWC',
    'aura': 'Aura Component', 'flows': 'Flow', 'objects': 'Custom Object',
    'layouts': 'Layout', 'profiles': 'Profile', 'permissionsets': 'Permission Set',
    'pages': 'Visualforce Page', 'components': 'VF Component', 'staticresources': 'Static Resource',
    'tabs': 'Tab', 'labels': 'Custom Label', 'customMetadata': 'Custom Metadata',
    'namedCredentials': 'Named Credential', 'email': 'Email Template',
    'reports': 'Report', 'dashboards': 'Dashboard',
    'omniIntegrationProcedures': 'OmniStudio Integration Procedure',
    'omniDataTransforms': 'OmniStudio Data Transform',
}


def text_node(t, bold=False, code=False):
    node = {'type': 'text', 'text': t}
    marks = []
    if bold:
        marks.append({'type': 'strong'})
    if code:
        marks.append({'type': 'code'})
    if marks:
        node['marks'] = marks
    return node


def link_node(label, href):
    return {'type': 'text', 'text': label, 'marks': [{'type': 'link', 'attrs': {'href': href}}]}


def para(*nodes):
    return {'type': 'paragraph', 'content': list(nodes)}


def list_item(*nodes):
    return {'type': 'listItem', 'content': [para(*nodes)]}


def cell(content, header=False):
    return {'type': 'tableHeader' if header else 'tableCell', 'attrs': {}, 'content': [content]}


def trow(cells):
    return {'type': 'tableRow', 'content': cells}


def build_file_table(raw):
    file_rows = []
    for line in raw.strip().splitlines():
        parts = line.split('\t')
        if not parts or not parts[0]:
            continue
        sc = parts[0][0]
        path = parts[2] if sc in ('R', 'C') and len(parts) > 2 else parts[1] if len(parts) > 1 else ''
        if not path:
            continue
        segs = path.replace('\\', '/').split('/')
        meta_type = next((TYPE_MAP[s] for s in segs[:-1] if s in TYPE_MAP), 'Other')
        file_rows.append((segs[-1], meta_type, CHANGE_MAP.get(sc, sc)))

    MAX = 50
    truncated = len(file_rows) > MAX
    file_rows = file_rows[:MAX]

    if not file_rows:
        return []

    header = trow([cell(para(text_node('File', bold=True)), header=True),
                   cell(para(text_node('Metadata Type', bold=True)), header=True),
                   cell(para(text_node('Change', bold=True)), header=True)])
    data_rows = [trow([cell(para(text_node(f, code=True))),
                       cell(para(text_node(t))),
                       cell(para(text_node(c)))])
                 for f, t, c in file_rows]
    nodes = [
        para(text_node('Changed Files', bold=True)),
        {'type': 'table',
         'attrs': {'isNumberColumnEnabled': False, 'layout': 'default'},
         'content': [header] + data_rows},
    ]
    if truncated:
        nodes.append(para(text_node(f'... and more files (showing first {MAX})')))
    return nodes


def resolve_keys(e):
    """Resolve the set of JIRA ticket keys to comment on, preserving first-seen order."""
    project = (e.get('JIRA_PROJECT_KEY') or 'GDP').strip().upper()
    key_pattern = re.compile(rf'\b{re.escape(project)}-\d+\b', re.IGNORECASE)

    ordered = []
    seen = set()

    def add(candidate):
        k = candidate.strip().upper()
        if k and k not in seen:
            seen.add(k)
            ordered.append(k)

    # 1) Explicit keys win.
    explicit = f"{e.get('JIRA_KEYS', '')} {e.get('JIRA_KEY', '')}"
    for m in re.findall(r'[A-Za-z][A-Za-z0-9]+-\d+', explicit):
        add(m)

    # 2) Otherwise scan free-text sources for <PROJECT>-<number>.
    if not ordered:
        sources = ' '.join(filter(None, [
            e.get('JIRA_SOURCES', ''),
            e.get('HEAD_BRANCH', ''),
            e.get('PR_TITLE', ''),
            e.get('COMMIT_MSG', ''),
        ]))
        for m in key_pattern.findall(sources):
            add(m)

    return ordered


def build_comment(e):
    status = e.get('JOB_STATUS', 'success')
    icon = '✅' if status == 'success' else ('⚠️' if status == 'cancelled' else '❌')
    comment_type = e.get('COMMENT_TYPE', 'deploy')
    target = e.get('TARGET_BRANCH', '')

    if comment_type == 'pr':
        verb = 'Passed' if status == 'success' else ('Cancelled' if status == 'cancelled' else 'Failed')
        heading = f'{icon} PR Validation {verb} — '
        items = []
        if e.get('PR_URL') and e.get('PR_TITLE'):
            items.append(list_item(text_node('PR: '), link_node(e['PR_TITLE'], e['PR_URL'])))
        items.append(list_item(text_node(f'Author: {e.get("ACTOR", "unknown")}')))
        if e.get('HEAD_BRANCH'):
            items.append(list_item(text_node('Source branch: '), text_node(e['HEAD_BRANCH'], code=True)))
        items.append(list_item(link_node('View run', e.get('RUN_URL', ''))))
    else:
        verb = 'Succeeded' if status == 'success' else ('Cancelled' if status == 'cancelled' else 'Failed')
        heading = f'{icon} Deployment {verb} — '
        sha = (e.get('DEPLOY_SHA', '') or '')[:7]
        commit_msg = e.get('COMMIT_MSG', '')
        items = [list_item(text_node('Environment: '), text_node(target, code=True))]
        if e.get('PR_URL') and e.get('PR_TITLE'):
            items.append(list_item(text_node('Merged PR: '), link_node(e['PR_TITLE'], e['PR_URL'])))
        if sha:
            items.append(list_item(text_node('Commit: '), text_node(sha, code=True),
                                   text_node(f' — {commit_msg}' if commit_msg else '')))
        items.append(list_item(text_node(f'Triggered by: {e.get("ACTOR", "unknown")}')))
        items.append(list_item(link_node('View run', e.get('RUN_URL', ''))))

    content = [
        para(text_node(heading), text_node(target, code=True)),
        {'type': 'bulletList', 'content': items},
    ] + build_file_table(e.get('CHANGED_FILES', ''))

    return {'body': {'type': 'doc', 'version': 1, 'content': content}}


def post_comment(base_url, creds, jira_key, payload):
    url = f'{base_url.rstrip("/")}/rest/api/3/issue/{jira_key}/comment'
    req = urllib.request.Request(
        url, data=json.dumps(payload).encode(),
        headers={'Content-Type': 'application/json', 'Authorization': f'Basic {creds}'})
    urllib.request.urlopen(req)


def main():
    e = os.environ

    base_url = e.get('JIRA_BASE_URL', '').strip()
    user_email = e.get('JIRA_USER_EMAIL', '').strip()
    api_token = e.get('JIRA_API_TOKEN', '').strip()
    if not base_url or not user_email or not api_token:
        print('JIRA credentials not fully configured (JIRA_BASE_URL / JIRA_USER_EMAIL / JIRA_API_TOKEN) — skipping.')
        return 0

    keys = resolve_keys(e)
    if not keys:
        project = (e.get('JIRA_PROJECT_KEY') or 'GDP').strip().upper()
        print(f'No {project}-NNN ticket key found in branch, PR title or commit messages — skipping.')
        return 0

    payload = build_comment(e)
    creds = base64.b64encode(f'{user_email}:{api_token}'.encode()).decode()

    failures = 0
    for key in keys:
        try:
            post_comment(base_url, creds, key, payload)
            print(f'JIRA comment posted to {key}')
        except urllib.error.HTTPError as ex:
            failures += 1
            print(f'::warning::Failed to post JIRA comment to {key}: {ex.code} {ex.read().decode()}',
                  file=sys.stderr)
        except urllib.error.URLError as ex:
            failures += 1
            print(f'::warning::Failed to reach JIRA for {key}: {ex.reason}', file=sys.stderr)

    # Fail the step only if every attempted post failed.
    return 1 if failures and failures == len(keys) else 0


if __name__ == '__main__':
    sys.exit(main())
