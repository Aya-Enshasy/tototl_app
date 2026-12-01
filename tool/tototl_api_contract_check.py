"""Offline contract check for changed Flutter payment and wallet routes.

Usage:
    python tool/tototl_api_contract_check.py '/path/to/openapi.json'

This is a structural API-path check, not a replacement for flutter analyze,
unit tests, or authenticated end-to-end tests against Laravel/Stripe.
"""
import json
import pathlib
import sys

EXPECTED = {
    ('POST', '/v1/company/contracts/{contract}/quote'),
    ('POST', '/v1/company/contracts/{contract}/fund'),
    ('GET', '/v1/company/contracts/{contract}/collect/{attempt}'),
    ('GET', '/v1/subscription'),
    ('POST', '/v1/subscriptions'),
    ('POST', '/v1/subscriptions/{userSubscription}/change-plan'),
    ('POST', '/v1/subscriptions/{userSubscription}/cancel'),
    ('GET', '/v1/pilot/wallet'),
    ('GET', '/v1/pilot/wallet/transactions'),
    ('GET', '/v1/pilot/wallet/withdrawals'),
    ('POST', '/v1/pilot/wallet/withdrawals'),
    ('POST', '/v1/pilot/wallet/withdrawals/{withdrawal}/cancel'),
    ('GET', '/v1/pilot/wallet/withdrawal-methods'),
    ('GET', '/v1/pilot/payout-accounts'),
    ('POST', '/v1/pilot/payout-accounts'),
    ('DELETE', '/v1/pilot/payout-accounts/{pilotPayoutAccount}'),
    ('GET', '/v1/admin/wallet/withdrawals'),
    ('GET', '/v1/admin/wallet/withdrawals/{withdrawal}'),
    ('POST', '/v1/admin/wallet/withdrawals/{withdrawal}/approve'),
    ('POST', '/v1/admin/wallet/withdrawals/{withdrawal}/reject'),
    ('POST', '/v1/admin/wallet/withdrawals/{withdrawal}/mark-paid'),
    ('POST', '/v1/admin/wallet/withdrawals/{withdrawal}/reverse'),
}


def main():
    if len(sys.argv) != 2:
        sys.exit('Usage: python tool/tototl_api_contract_check.py path/to/openapi.json')
    raw = json.loads(pathlib.Path(sys.argv[1]).read_text(encoding='utf-8'))
    found = {(method.upper(), route)
             for route, ops in raw['paths'].items() for method in ops}
    missing = sorted(EXPECTED - found)
    for method, route in missing:
        print('MISSING', method, route)
    print(f'Checked {len(EXPECTED)} required routes; missing {len(missing)}')
    if missing:
        sys.exit(1)
    print('PASS - contract endpoints exist in supplied OpenAPI specification')


if __name__ == '__main__':
    main()
