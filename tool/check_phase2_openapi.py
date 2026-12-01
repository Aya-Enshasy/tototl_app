#!/usr/bin/env python3
"""Static route existence check against the supplied TOTOTL OpenAPI export.

Usage: python tool/check_phase2_openapi.py '/path/to/document (4).json'
This does NOT test live backend behavior or build Flutter.
"""
import json
import pathlib
import sys

EXPECTED = {
    '/v1/admin/contracts/{contract}': ['get'],
    '/v1/admin/contracts/{contract}/ledger': ['get'],
    '/v1/admin/contracts/{contract}/adjudications': ['get', 'post'],
    '/v1/admin/contracts/{contract}/dispute': ['post'],
    '/v1/admin/contracts/{contract}/dispute/resolve': ['post'],
    '/v1/admin/adjudications/{adjudication}/execute': ['post'],
    '/v1/admin/adjudications/{adjudication}/release': ['post'],
    '/v1/admin/payments/{payment}': ['get'],
    '/v1/admin/payments/{payment}/refund': ['post'],
    '/v1/admin/payments/{payment}/clawback': ['post'],
    '/v1/admin/subscriptions/{subscription}/refund': ['post'],
    '/v1/admin/withdrawal-methods': ['get', 'post'],
    '/v1/admin/withdrawal-methods/types': ['get'],
    '/v1/admin/withdrawal-methods/countries': ['get'],
    '/v1/admin/withdrawal-methods/{withdrawalMethod}': ['get', 'patch'],
    '/v1/admin/withdrawal-methods/{withdrawalMethod}/deactivate': ['post'],
    '/v1/admin/payment-providers': ['get', 'post'],
    '/v1/admin/payment-providers/{paymentProviderConfig}/deactivate': ['post'],
    '/v1/admin/fee-policies': ['get', 'post'],
}


def check(openapi):
    paths = openapi['paths']
    missing = [(method.upper(), route) for route, methods in EXPECTED.items()
               for method in methods if method not in paths.get(route, {})]
    print(f'Checked {sum(map(len, EXPECTED.values()))} route-method pairs in {len(EXPECTED)} paths')
    for method, route in missing:
        print(f'MISSING {method} {route}')
    return not missing


if __name__ == '__main__':
    filename = pathlib.Path(sys.argv[1])
    sys.exit(0 if check(json.loads(filename.read_text(encoding='utf-8'))) else 1)
