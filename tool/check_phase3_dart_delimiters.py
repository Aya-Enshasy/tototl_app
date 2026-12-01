#!/usr/bin/env python3
"""Best-effort Dart string/comment-aware delimiter check; not a compiler."""
from pathlib import Path
import sys
R=Path(__file__).resolve().parent.parent
TARGETS=[
 R/'lib/core/network/api_client.dart',
 R/'lib/core/network/transient_request_policy.dart',
 R/'lib/core/network/request_error_message.dart',
 R/'lib/core/widgets/network_shimmer.dart',
 R/'lib/features/company/services/company_checkout_prewarmer.dart',
 R/'lib/features/company/services/pending_stripe_checkout_store.dart',
 R/'lib/features/company/screens/contract/company_contract_detail_screen.dart',
 R/'lib/features/company/screens/contract/company_funding_checkout_screen.dart',
 R/'lib/features/company/screens/contract/company_contracts_screen.dart',
 R/'lib/features/company/screens/home/company_home_screen.dart',
 *sorted((R/'test').glob('phase3_*.dart')),
]
class ParseError(Exception): pass

def scan(s):
  pairs={')':'(',']':'[','}':'{'}
  n=len(s)
  def code(i,end_interp=False):
    stack=[]
    while i<n:
      c=s[i]
      if s.startswith('//',i):
        j=s.find('\n',i);i=n if j<0 else j+1;continue
      if s.startswith('/*',i):
        depth=1;i+=2
        while i<n and depth:
          if s.startswith('/*',i): depth+=1;i+=2
          elif s.startswith('*/',i): depth-=1;i+=2
          else:i+=1
        if depth:raise ParseError('unclosed block comment')
        continue
      if c in ('\"',"'"):
        i=string(i,c, raw=i>0 and s[i-1]=='r');continue
      if c in '([{': stack.append((c,i));i+=1;continue
      if c in ')]}':
        if end_interp and c=='}' and not stack: return i+1
        if not stack or stack[-1][0]!=pairs[c]:
          raise ParseError(f'mismatched delimiter {c} at {i}')
        stack.pop();i+=1;continue
      i+=1
    if stack:raise ParseError('unclosed delimiter '+repr(stack[-1]))
    if end_interp:raise ParseError('unterminated string interpolation')
    return i
  def string(i,q,raw=False):
    triple=s.startswith(q*3,i); width=3 if triple else 1;i+=width
    while i<n:
      if s.startswith(q*width,i): return i+width
      if not raw and s[i]=='\\':i+=2;continue
      if not raw and s.startswith('${',i):i=code(i+2,end_interp=True);continue
      i+=1
    raise ParseError('unclosed string')
  code(0)

failures=[]
for p in TARGETS:
  try:scan(p.read_text())
  except ParseError as e:failures.append((p.relative_to(R).as_posix(),str(e)))
print(f'Lexical delimiter checks: {len(TARGETS)} Dart files; errors={len(failures)}')
for x in failures:print(x)
sys.exit(1 if failures else 0)
