#!/usr/bin/env python3
"""Build the bundled OpenAPI document from the one Nexus publishes.

    curl -sS -o scripts/upstream-openapi.json https://nexus.gerowallet.io/v3/api-docs
    python3 scripts/fix-openapi.py [upstream.json] [output.json]

Defaults: ``scripts/upstream-openapi.json`` in, and
``Sources/SwiftNexusAPI/openapi.json`` out. Python 3 stdlib only. Running it
again on the same input gives the same output.

Nexus publishes its document from Springdoc. swift-openapi-generator rejects
or mis-reads a few parts of it:

1. A parameter with no ``schema`` (``api_key`` on the Midnight indexer GraphQL
   route) is rejected. It gets ``type: string``.

2. Two root tags share the name ``Cardano · Assets``. OpenAPIKit requires
   unique tag names, so the duplicates are merged and their descriptions
   joined.

3. A path parameter in the URL template but missing from ``parameters``
   (``DELETE /api/blueprints/{id}``) is rejected. It is declared as a
   required string.

4. Most success responses are declared under the ``*/*`` media type, because
   the controllers do not set ``produces``. swift-openapi-generator cannot
   attach a schema to a wildcard, so the body would be an untyped
   ``HTTPBody``. Success responses with a structured schema (object, array,
   ``$ref``, number) are moved to ``application/json``. Plain ``string``
   bodies keep their media types.

5. Error responses (4xx, 5xx) are declared five different ways: a ``string``
   schema with a JSON object example, ``MarketDataErrorResponse``, or the
   success schema copied by Springdoc (an error answering as ``PoolDto[]``).
   They all point at one ``ErrorResponse`` schema with every field optional
   (``error``, ``errorCode``, ``message``, ``status``, ``retryAfter``,
   ``details``, ``timestamp``), which matches every documented example.

6. Springdoc makes operation IDs unique with numeric suffixes in controller
   order (``getLatestBlock`` is Bitcoin, ``getLatestBlock_1`` is Cardano), so
   names are ambiguous and can swap when upstream adds a controller. Suffixes
   are dropped, operations on other chains get a chain prefix
   (``btcGetLatestBlock``, ``solSubmit``, ``midnightSubmit``,
   ``evmFees``), and the Cardano governance DRep search routes get a
   ``Governance`` name. The script fails if a name is still not unique.

7. Three list routes declare a single object but answer with an array:
   ``GET /api/pools`` (``PoolDto``), ``POST /api/transactions/evaluate``
   (``RedeemerEvalDto``, "one entry per redeemer") and
   ``POST /api/transactions/utxos`` (``UtxoDto``, one per requested
   reference). Their success schemas become arrays.
"""

from __future__ import annotations

import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DEFAULT_IN = ROOT / "scripts/upstream-openapi.json"
DEFAULT_OUT = ROOT / "Sources/SwiftNexusAPI/openapi.json"
METHODS = {"get", "put", "post", "delete", "patch", "head", "options", "trace"}


def fail(message: str) -> None:
    sys.exit(f"fix-openapi: {message}")


def operations(doc: dict):
    for path, item in doc["paths"].items():
        for method, op in item.items():
            if method in METHODS:
                yield path, method, op


def fix_parameter_schemas(doc: dict) -> int:
    count = 0
    for _, _, op in operations(doc):
        for param in op.get("parameters") or []:
            if not ({"schema", "content", "$ref"} & param.keys()):
                param["schema"] = {"type": "string"}
                count += 1
    return count


def declare_path_parameters(doc: dict) -> int:
    count = 0
    for path, _, op in operations(doc):
        params = op.get("parameters") or []
        declared = {p.get("name") for p in params if p.get("in") == "path"}
        for name in re.findall(r"\{([^}]+)\}", path):
            if name not in declared:
                params.append({"name": name, "in": "path", "required": True, "schema": {"type": "string"}})
                count += 1
        if params:
            op["parameters"] = params
    return count


NEXUS_ERROR = {
    "type": "object",
    "description": "The body of an error response. Every field is optional.",
    "properties": {
        "error": {"type": "string", "description": "A short error title."},
        "errorCode": {"type": "string", "description": "A fixed code, such as MISSING_API_KEY."},
        "message": {"type": "string", "description": "What went wrong."},
        "status": {"type": "integer", "description": "The HTTP status code."},
        "retryAfter": {"type": "integer", "description": "Seconds to wait before retrying."},
        "details": {"type": "array", "items": {"type": "string"}},
        "timestamp": {"type": "string"},
    },
}
STRUCTURED = {"object", "array", "integer", "number", "boolean"}


def is_structured(schema: dict) -> bool:
    return "$ref" in schema or schema.get("type") in STRUCTURED or bool(
        {"allOf", "oneOf", "anyOf", "properties"} & schema.keys()
    )


def fix_success_media(doc: dict) -> int:
    count = 0
    for _, _, op in operations(doc):
        for status, response in (op.get("responses") or {}).items():
            content = response.get("content")
            if not status.startswith("2") or not content or "*/*" not in content:
                continue
            wildcard = content["*/*"]
            if not is_structured(wildcard.get("schema", {})):
                continue
            del content["*/*"]
            content.setdefault("application/json", wildcard)
            count += 1
    return count


def fix_error_responses(doc: dict) -> int:
    count = 0
    for _, _, op in operations(doc):
        for status, response in (op.get("responses") or {}).items():
            if status[:1] not in ("4", "5"):
                continue
            examples = [m.get("example", m.get("schema", {}).get("example"))
                        for m in (response.get("content") or {}).values()]
            example = next((e for e in examples if isinstance(e, dict)), None)
            media = {"schema": {"$ref": "#/components/schemas/ErrorResponse"}}
            if example is not None:
                media["example"] = example
            response["content"] = {"application/json": media}
            count += 1
    return count


CHAIN_PREFIXES = [
    ("/api/btc/", "btc"),
    ("/api/sol/", "sol"),
    ("/api/midnight/", "midnight"),
    ("/api/v1/evm/", "evm"),
]
# (method, path) -> operation ID, for names that clash on Cardano itself.
RENAMES = {
    ("get", "/api/governance/dreps"): "searchGovernanceDReps",
    ("get", "/api/governance/dreps/{drepId}"): "getGovernanceDRep",
    ("get", "/api/governance/dreps/{drepId}/delegators"): "getGovernanceDRepDelegators",
}


def rename_operations(doc: dict) -> int:
    renamed = 0
    seen: dict[str, str] = {}
    for path, method, op in operations(doc):
        old = op["operationId"]
        new = RENAMES.get((method, path)) or re.sub(r"_[0-9]+$", "", old)
        for prefix, chain in CHAIN_PREFIXES:
            if path.startswith(prefix) and not new.lower().startswith(chain):
                new = chain + new[0].upper() + new[1:]
        if new in seen:
            fail(f"operationId {new} is used by {seen[new]} and {method.upper()} {path}")
        seen[new] = f"{method.upper()} {path}"
        if new != old:
            op["operationId"] = new
            renamed += 1
    missing = [key for key in RENAMES if key[1] not in doc["paths"]]
    if missing:
        fail(f"renamed operations not found: {missing}")
    return renamed


# (method, path) whose 200 schema is one item of the array the route returns.
ARRAY_RESPONSES = [
    ("get", "/api/pools"),
    ("post", "/api/transactions/evaluate"),
    ("post", "/api/transactions/utxos"),
]


def fix_array_responses(doc: dict) -> int:
    count = 0
    for method, path in ARRAY_RESPONSES:
        try:
            media = doc["paths"][path][method]["responses"]["200"]["content"]["application/json"]
        except KeyError:
            fail(f"{method.upper()} {path} has no JSON 200 response")
        schema = media["schema"]
        if schema.get("type") != "array":
            media["schema"] = {"type": "array", "items": schema}
            count += 1
    return count


def merge_tags(doc: dict) -> int:
    merged: dict[str, dict] = {}
    duplicates = 0
    for tag in doc.get("tags", []):
        name = tag["name"]
        if name in merged:
            duplicates += 1
            first = merged[name]
            extra = tag.get("description")
            if extra and extra != first.get("description"):
                first["description"] = "; ".join(filter(None, [first.get("description"), extra]))
        else:
            merged[name] = dict(tag)
    doc["tags"] = list(merged.values())
    return duplicates


def main() -> None:
    source = Path(sys.argv[1]) if len(sys.argv) > 1 else DEFAULT_IN
    target = Path(sys.argv[2]) if len(sys.argv) > 2 else DEFAULT_OUT
    doc = json.loads(source.read_text())

    report = {
        "parameter schemas": fix_parameter_schemas(doc),
        "duplicate tags": merge_tags(doc),
        "path parameters": declare_path_parameters(doc),
        "*/* success bodies": fix_success_media(doc),
        "error responses": fix_error_responses(doc),
        "renamed operations": rename_operations(doc),
        "array responses": fix_array_responses(doc),
    }
    doc.setdefault("components", {}).setdefault("schemas", {})["ErrorResponse"] = NEXUS_ERROR

    target.write_text(json.dumps(doc, indent=2, ensure_ascii=False) + "\n")
    summary = ", ".join(f"{n} {what}" for what, n in report.items())
    print(f"{len(doc['paths'])} paths; {summary} -> {target.relative_to(ROOT)}")


if __name__ == "__main__":
    main()
