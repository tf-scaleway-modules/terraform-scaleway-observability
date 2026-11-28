"""Redacts the allowed location of the Cockpit token keys from a JSON document.

The only allowed place for a key is the `secret_key` attribute of a
`scaleway_cockpit_token` (documented DEVIATION(terraform-security)): in the
state, and in the prior state of a plan. Usage: strip_allowed.py IN OUT; prints
the number of redactions.
"""
import json
import sys


def walk(node, in_token, counter):
    if isinstance(node, dict):
        in_token = in_token or node.get("type") == "scaleway_cockpit_token"
        for key, value in node.items():
            if in_token and key == "secret_key" and isinstance(value, str) and value:
                node[key] = "ALLOWED-LOCATION"
                counter[0] += 1
            else:
                walk(value, in_token, counter)
    elif isinstance(node, list):
        for item in node:
            walk(item, in_token, counter)


doc = json.load(open(sys.argv[1]))
count = [0]
walk(doc, False, count)
json.dump(doc, open(sys.argv[2], "w"))
print(count[0])
