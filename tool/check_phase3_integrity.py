#!/usr/bin/env python3
"""Static checks; intentionally DOES NOT claim to run Flutter or an HTTP server.
Usage: python tool/check_phase3_integrity.py '<path to document (4).json>'
"""
import json, pathlib, re, sys, collections, csv

root = pathlib.Path(__file__).resolve().parent.parent
api_file = pathlib.Path(sys.argv[1]) if len(sys.argv)>1 else root / 'document (4).json'
errors=[]
results={}
files=list((root/'lib').rglob('*.dart'))
text={str(p.relative_to(root)):p.read_text(encoding='utf-8') for p in files}
api=json.loads(api_file.read_text(encoding='utf-8'))
paths=set(api['paths'])
ops={(p,k.lower()) for p,entry in api['paths'].items() for k in entry if k.lower() in ('get','post','patch','put','delete')}
results['openapi_paths']=len(paths)
results['openapi_operations']=len(ops)
results['dart_source_files']=len(files)

endpoint_source=(root/'lib/core/network/api_endpoints.dart').read_text()
refs=set()
for body in text.values():
    refs.update(re.findall(r'ApiEndpoints\.([a-zA-Z_]\w*)',body))
names=set(re.findall(r'\bstatic\s+(?:const\s+)?(?:String|final\s+String)\s+([a-zA-Z_]\w*)\b',endpoint_source))
names.update(re.findall(r'\bstatic\s+String\s+([a-zA-Z_]\w*)\s*\(',endpoint_source))
names.update(re.findall(r'\bstatic\s+String\s+get\s+([a-zA-Z_]\w*)',endpoint_source))
undefined=sorted(refs-names-{'_'})
results['api_endpoint_references']=len(refs)
results['undefined_api_endpoint_members']=undefined
if undefined: errors.append(f'Undefined ApiEndpoints members: {undefined}')

# Normalize dynamic IDs; no need to guess parameter variable names.
path_strings=re.findall(r"['\"](/(?:[A-Za-z0-9_/$?=&.{}-]+))['\"]",endpoint_source)
def norm(path):
    path=path.split('?')[0]
    path=re.sub(r'\$\{[^}]+\}', '{id}', path)
    path=re.sub(r'\$[a-zA-Z_]\w*', '{id}', path)
    return re.sub(r'\{[^}]+\}', '{id}', path).rstrip('/')
api_norm={norm(p) for p in paths}
known=[]; unmatched=[]
for path in sorted(set(path_strings)):
    if path.startswith('/api/') or path.startswith('/v1/'):
        normalized=norm(path if path.startswith('/v1/') else path[len('/api'):])
    else:
        normalized=norm('/v1'+path)
    (known if normalized in api_norm else unmatched).append(path)
results['declared_endpoint_templates']=len(set(path_strings))
results['openapi_matching_templates']=len(known)
results['templates_not_in_supplied_openapi']=unmatched
# Legacy backend can have valid routes absent from the newest OpenAPI.

# Additionally verify the HTTP METHOD for all directly resolvable Dart calls.
consts=dict(re.findall(r"static\s+const\s+String\s+(\w+)\s*=\s*'([^']+)'\s*;",endpoint_source))
arrows=dict(re.findall(r"static\s+String\s+(\w+)\s*\([^)]*\)\s*=>\s*'([^']+)'\s*;",endpoint_source,flags=re.S))
blocks=dict(re.findall(r"static\s+String\s+(\w+)\s*\([^)]*\)\s*\{\s*return\s*'([^']+)'\s*;",endpoint_source,flags=re.S))
endpoint_members={**consts,**arrows,**blocks}
normalized_ops={(norm(path),method) for path,method in ops}
direct_checked=[];direct_mismatch=[]
for relative,body in text.items():
    for match in re.finditer(r'\.(get|post|put|patch|delete)\s*\(\s*ApiEndpoints\.(\w+)',body):
        method,member=match.groups()
        template=endpoint_members.get(member)
        if template is None:
            continue
        complete=template if template.startswith('/v1/') else '/v1'+template
        check=(norm(complete),method)
        if check in normalized_ops:
            direct_checked.append((relative,method,member,check[0]))
        else:
            direct_mismatch.append((relative,method,member,check[0]))
results['verified_direct_method_calls']=len(direct_checked)
results['direct_method_mismatches']=direct_mismatch
if direct_mismatch: errors.append(f'{len(direct_mismatch)} incorrect direct HTTP method/route calls')

# A full route inventory is useful for testing on a staging Laravel backend.
# Not every OpenAPI operation belongs in the mobile client (e.g. cron/webhook).
referenced_routes=set(norm('/v1'+s) if not s.startswith('/v1/') else norm(s)
                      for s in path_strings)
called_pairs={(path,method) for _,method,_,path in direct_checked}
with (root/'tool/phase3_api_route_matrix.csv').open('w',newline='',encoding='utf-8-sig') as file:
    writer=csv.writer(file)
    writer.writerow(['openapi_path','http_method','declared_endpoint_template',
                     'direct_call_covered','needs_staging_validation'])
    for path,method in sorted(ops):
        template=norm(path)
        writer.writerow([path,method.upper(),
            'YES' if template in referenced_routes else 'NO',
            'YES' if (template,method) in called_pairs else 'NO',
            'YES'])

must={
 ('/v1/company/contracts/{contract}/quote','post'),
 ('/v1/company/contracts/{contract}/fund','post'),
 ('/v1/company/contracts/{contract}/collect/{attempt}','get'),
 ('/v1/company/contracts/{contract}','get'),
 ('/v1/company/payments','get'),
 ('/v1/contracts/{contract}','get'),
 ('/v1/contracts/{contract}/accept','post'),
 ('/v1/contracts/{contract}/start-work','post'),
 ('/v1/contracts/{contract}/submissions','post'),
 ('/v1/company/contracts/{contract}/cancel','post'),
 ('/v1/company/contracts/{contract}/terminate','post'),
 ('/v1/pilot/wallet','get'),
 ('/v1/pilot/wallet/transactions','get'),
 ('/v1/admin/contracts/{contract}/ledger','get'),
 ('/v1/admin/contracts/{contract}/adjudications','post'),
 ('/v1/admin/adjudications/{adjudication}/execute','post'),
 ('/v1/subscriptions','post'),
}
missing=sorted(must-ops)
results['critical_routes_checked']=len(must)
results['critical_routes_missing']=missing
if missing: errors.append(f'Missing critical OpenAPI routes: {missing}')

imports=0
missing_imports=[]
for rel,body in text.items():
    for imp in re.findall(r"(?:import|export|part)\s+['\"]([^'\"]+)['\"]",body):
        if imp.startswith(('dart:','package:flutter/','package:dio/','package:')) and not imp.startswith('package:tototl_app/'):
            continue
        imports+=1
        if imp.startswith('package:tototl_app/'):
            target=root/'lib'/imp[len('package:tototl_app/'):]
        elif not ':' in imp:
            target=(root/rel).parent/imp
        else:
            continue
        if not target.is_file():
            missing_imports.append((rel,imp))
results['internal_imports_checked']=imports
results['missing_internal_imports']=missing_imports
if missing_imports: errors.append(f'{len(missing_imports)} missing imports')

client=text['lib/core/network/api_client.dart']
prewarm=text['lib/features/company/services/company_checkout_prewarmer.dart']
checkout=text['lib/features/company/screens/contract/company_funding_checkout_screen.dart']
detail=text['lib/features/company/screens/contract/company_contract_detail_screen.dart']
checks={
 'read_retry_is_get_only':'_getWithRetry(' in client and 'return _limited(() => _dio.post<dynamic>(' in client,
 'transient_policy_allows_429_500_503':all(s in text['lib/core/network/transient_request_policy.dart'] for s in ['status == 429','status == 500','status == 503']),
 'cooldown_wait_not_local_429':'await _waitForCooldown();' in client and 'Too many requests. Please retry later.' not in client,
 'global_fifo_and_pacing':'maxConcurrent: 2' in client and '_paceDispatch()' in client,
 'mark_before_funding_post':prewarm.index('await store.markUncertain(id)') < prewarm.index('await service.fundWithRedirect(id, ref)'),
 'prewarm_checks_pending_first':prewarm.index('findPendingAttemptForContract') < prewarm.index('fundWithRedirect(id, ref)'),
 'browser_opens_prepared_uri':'prepared.canOpenImmediately' in checkout and 'unawaited(_openCheckout())' in checkout,
 'detail_waits_single_preparation':'session = await _fundingPreparation' in detail,
 'no_payment_token_logging':'client_secret' not in prewarm and 'checkoutUri.toString()' not in detail,
}
results['safety_checks']=checks
for label,ok in checks.items():
    if not ok: errors.append('Failed safety check: '+label)
results['errors']=errors
print(json.dumps(results,ensure_ascii=False,indent=2))
sys.exit(1 if errors else 0)
